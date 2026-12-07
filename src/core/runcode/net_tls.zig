const std = @import("std");
const builtin = @import("builtin");

pub const libssl_missing_message = "TLS serve needs the system OpenSSL 3 library (libssl.so.3); it was not found on this machine";

pub const LoadError = error{LibsslUnavailable};

const SSL_CTX = opaque {};
const SSL = opaque {};
const SSL_METHOD = opaque {};

const SSL_FILETYPE_PEM: c_int = 1;
const SSL_ERROR_WANT_READ: c_int = 2;
const SSL_ERROR_WANT_WRITE: c_int = 3;
const SSL_ERROR_ZERO_RETURN: c_int = 6;

const Api = struct {
    lib: std.DynLib,
    tls_server_method: *const fn () callconv(.c) *const SSL_METHOD,
    ctx_new: *const fn (*const SSL_METHOD) callconv(.c) ?*SSL_CTX,
    ctx_free: *const fn (*SSL_CTX) callconv(.c) void,
    ctx_use_chain_file: *const fn (*SSL_CTX, [*:0]const u8) callconv(.c) c_int,
    ctx_use_key_file: *const fn (*SSL_CTX, [*:0]const u8, c_int) callconv(.c) c_int,
    ctx_check_key: *const fn (*SSL_CTX) callconv(.c) c_int,
    ssl_new: *const fn (*SSL_CTX) callconv(.c) ?*SSL,
    ssl_free: *const fn (*SSL) callconv(.c) void,
    ssl_set_fd: *const fn (*SSL, c_int) callconv(.c) c_int,
    ssl_accept: *const fn (*SSL) callconv(.c) c_int,
    ssl_read: *const fn (*SSL, [*]u8, c_int) callconv(.c) c_int,
    ssl_write: *const fn (*SSL, [*]const u8, c_int) callconv(.c) c_int,
    ssl_get_error: *const fn (*SSL, c_int) callconv(.c) c_int,
    ssl_shutdown: *const fn (*SSL) callconv(.c) c_int,
};

var api_cache: ?*Api = null;
var library_names: []const []const u8 = &.{ "libssl.so.3", "libssl.so" };

fn loadApi() LoadError!*Api {
    if (comptime builtin.target.os.tag == .windows) return error.LibsslUnavailable;
    if (api_cache) |loaded| return loaded;
    const allocator = std.heap.c_allocator;
    const api = allocator.create(Api) catch return error.LibsslUnavailable;
    errdefer allocator.destroy(api);
    var lib = for (library_names) |name| {
        break std.DynLib.open(name) catch continue;
    } else return error.LibsslUnavailable;
    errdefer lib.close();
    api.lib = lib;
    api.tls_server_method = lib.lookup(@TypeOf(api.tls_server_method), "TLS_server_method") orelse return error.LibsslUnavailable;
    api.ctx_new = lib.lookup(@TypeOf(api.ctx_new), "SSL_CTX_new") orelse return error.LibsslUnavailable;
    api.ctx_free = lib.lookup(@TypeOf(api.ctx_free), "SSL_CTX_free") orelse return error.LibsslUnavailable;
    api.ctx_use_chain_file = lib.lookup(@TypeOf(api.ctx_use_chain_file), "SSL_CTX_use_certificate_chain_file") orelse return error.LibsslUnavailable;
    api.ctx_use_key_file = lib.lookup(@TypeOf(api.ctx_use_key_file), "SSL_CTX_use_PrivateKey_file") orelse return error.LibsslUnavailable;
    api.ctx_check_key = lib.lookup(@TypeOf(api.ctx_check_key), "SSL_CTX_check_private_key") orelse return error.LibsslUnavailable;
    api.ssl_new = lib.lookup(@TypeOf(api.ssl_new), "SSL_new") orelse return error.LibsslUnavailable;
    api.ssl_free = lib.lookup(@TypeOf(api.ssl_free), "SSL_free") orelse return error.LibsslUnavailable;
    api.ssl_set_fd = lib.lookup(@TypeOf(api.ssl_set_fd), "SSL_set_fd") orelse return error.LibsslUnavailable;
    api.ssl_accept = lib.lookup(@TypeOf(api.ssl_accept), "SSL_accept") orelse return error.LibsslUnavailable;
    api.ssl_read = lib.lookup(@TypeOf(api.ssl_read), "SSL_read") orelse return error.LibsslUnavailable;
    api.ssl_write = lib.lookup(@TypeOf(api.ssl_write), "SSL_write") orelse return error.LibsslUnavailable;
    api.ssl_get_error = lib.lookup(@TypeOf(api.ssl_get_error), "SSL_get_error") orelse return error.LibsslUnavailable;
    api.ssl_shutdown = lib.lookup(@TypeOf(api.ssl_shutdown), "SSL_shutdown") orelse return error.LibsslUnavailable;
    api_cache = api;
    return api;
}

pub const Context = struct {
    api: *Api,
    ctx: *SSL_CTX,

    pub const Error = LoadError || error{ CertificateLoadFailed, PrivateKeyLoadFailed, KeyMismatch, ContextFailed };

    pub fn load(cert_path: []const u8, key_path: []const u8) Error!Context {
        const api = try loadApi();
        const ctx = api.ctx_new(api.tls_server_method()) orelse return error.ContextFailed;
        errdefer api.ctx_free(ctx);
        var cert_z: [4096]u8 = undefined;
        var key_z: [4096]u8 = undefined;
        if (cert_path.len >= cert_z.len or key_path.len >= key_z.len) return error.CertificateLoadFailed;
        @memcpy(cert_z[0..cert_path.len], cert_path);
        cert_z[cert_path.len] = 0;
        @memcpy(key_z[0..key_path.len], key_path);
        key_z[key_path.len] = 0;
        if (api.ctx_use_chain_file(ctx, @ptrCast(&cert_z)) != 1) return error.CertificateLoadFailed;
        if (api.ctx_use_key_file(ctx, @ptrCast(&key_z), SSL_FILETYPE_PEM) != 1) return error.PrivateKeyLoadFailed;
        if (api.ctx_check_key(ctx) != 1) return error.KeyMismatch;
        return .{ .api = api, .ctx = ctx };
    }

    pub fn deinit(self: *Context) void {
        self.api.ctx_free(self.ctx);
    }
};

pub const Session = struct {
    alloc: std.mem.Allocator,
    api: *Api,
    ssl: *SSL,
    pending: []u8 = &.{},
    storage: [8192]u8 = undefined,

    pub const Error = error{ HandshakeFailed, TlsIoFailed, ConnectionClosed };

    pub fn accept(alloc: std.mem.Allocator, context: *Context, fd: std.posix.fd_t) Error!*Session {
        const api = context.api;
        const session = alloc.create(Session) catch return error.HandshakeFailed;
        errdefer alloc.destroy(session);
        const ssl = api.ssl_new(context.ctx) orelse return error.HandshakeFailed;
        errdefer api.ssl_free(ssl);
        if (api.ssl_set_fd(ssl, fd) != 1) return error.HandshakeFailed;
        if (api.ssl_accept(ssl) != 1) return error.HandshakeFailed;
        session.* = .{ .alloc = alloc, .api = api, .ssl = ssl };
        return session;
    }

    pub fn read(self: *Session, buf: []u8) Error!usize {
        while (true) {
            const count = self.api.ssl_read(self.ssl, buf.ptr, @intCast(buf.len));
            if (count > 0) return @intCast(count);
            const code = self.api.ssl_get_error(self.ssl, count);
            if (code == SSL_ERROR_ZERO_RETURN) return 0;
            if (code == SSL_ERROR_WANT_READ or code == SSL_ERROR_WANT_WRITE) continue;
            return error.TlsIoFailed;
        }
    }

    pub fn writeAll(self: *Session, bytes: []const u8) Error!void {
        var sent: usize = 0;
        while (sent < bytes.len) {
            const count = self.api.ssl_write(self.ssl, bytes.ptr + sent, @intCast(bytes.len - sent));
            if (count > 0) {
                sent += @intCast(count);
                continue;
            }
            const code = self.api.ssl_get_error(self.ssl, count);
            if (code == SSL_ERROR_WANT_READ or code == SSL_ERROR_WANT_WRITE) continue;
            return error.TlsIoFailed;
        }
    }

    pub fn takeByte(self: *Session) Error!u8 {
        if (self.pending.len == 0) {
            const count = try self.read(&self.storage);
            if (count == 0) return error.ConnectionClosed;
            self.pending = self.storage[0..count];
        }
        const byte = self.pending[0];
        self.pending = self.pending[1..];
        return byte;
    }

    pub fn destroy(self: *Session) void {
        _ = self.api.ssl_shutdown(self.ssl);
        self.api.ssl_free(self.ssl);
        self.alloc.destroy(self);
    }
};

test "a missing libssl is a clear LibsslUnavailable error, not a crash" {
    const saved_names = library_names;
    const saved_cache = api_cache;
    defer {
        library_names = saved_names;
        api_cache = saved_cache;
    }
    library_names = &.{"libfx-definitely-missing-ssl.so.0"};
    api_cache = null;
    try std.testing.expectError(error.LibsslUnavailable, loadApi());
    try std.testing.expect(std.mem.indexOf(u8, libssl_missing_message, "libssl.so.3") != null);
}
