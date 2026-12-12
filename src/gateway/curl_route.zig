const std = @import("std");
const http_pool = @import("../core/shared/http_pool.zig");
const io_mod = @import("../core/shared/io.zig");

pub const Response = struct {
    status: std.http.Status,
    body: []u8,
};

const max_response_bytes: usize = 32 * 1024 * 1024;
const stream_buffer_bytes: usize = 16 * 1024;
const proxy_env_names = [_][]const u8{ "HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy", "NO_PROXY", "no_proxy", "PATH", "HOME", "SSL_CERT_FILE", "SSL_CERT_DIR", "CURL_CA_BUNDLE" };

pub fn routesThroughCurl(url: []const u8) bool {
    if (!std.mem.startsWith(u8, url, "https://")) return false;
    const uri = std.Uri.parse(url) catch return false;
    if (http_pool.isLoopbackUri(uri)) return false;
    const proxy = io_mod.getenv("HTTPS_PROXY") orelse io_mod.getenv("https_proxy") orelse return false;
    return proxy.len > 0;
}

pub fn post(alloc: std.mem.Allocator, url: []const u8, headers: []const std.http.Header, payload: []const u8) !Response {
    return request(alloc, "POST", url, headers, payload);
}

pub fn request(alloc: std.mem.Allocator, method: []const u8, url: []const u8, headers: []const std.http.Header, payload: []const u8) !Response {
    const io = io_mod.getIo();
    const payload_path = try writePayload(alloc, payload);
    defer alloc.free(payload_path);
    defer std.Io.Dir.deleteFileAbsolute(io, payload_path) catch {};

    var env = try callEnv(alloc, method, url, headers, payload_path);
    defer env.deinit();
    const script = try callScript(alloc, method, headers, false);
    defer alloc.free(script);

    const result = try std.process.run(alloc, io, .{
        .argv = &.{ "/bin/sh", "-c", script },
        .environ_map = &env,
        .stdout_limit = .limited(max_response_bytes),
    });
    defer alloc.free(result.stdout);
    defer alloc.free(result.stderr);
    switch (result.term) {
        .exited => |code| if (code != 0) return error.CurlFailed,
        else => return error.CurlFailed,
    }
    const last_newline = std.mem.lastIndexOfScalar(u8, result.stdout, '\n') orelse return error.CurlFailed;
    const code_text = std.mem.trim(u8, result.stdout[last_newline + 1 ..], " \r\n");
    const code = std.fmt.parseInt(u10, code_text, 10) catch return error.CurlFailed;
    if (code == 0) return error.CurlFailed;
    return .{
        .status = @enumFromInt(code),
        .body = try alloc.dupe(u8, result.stdout[0..last_newline]),
    };
}

pub const Stream = struct {
    alloc: std.mem.Allocator,
    child: std.process.Child,
    payload_path: []u8,
    buffer: []u8,
    file_reader: std.Io.File.Reader,
    status: std.http.Status,
    waited: bool = false,

    pub fn body(self: *Stream) *std.Io.Reader {
        return &self.file_reader.interface;
    }

    pub fn finish(self: *Stream) !void {
        const io = io_mod.getIo();
        self.waited = true;
        const term = try self.child.wait(io);
        switch (term) {
            .exited => |code| if (code != 0) return error.CurlFailed,
            else => return error.CurlFailed,
        }
    }

    pub fn close(self: *Stream) void {
        const io = io_mod.getIo();
        if (!self.waited) self.child.kill(io);
        std.Io.Dir.deleteFileAbsolute(io, self.payload_path) catch {};
        self.alloc.free(self.payload_path);
        self.alloc.free(self.buffer);
    }
};

pub fn open(alloc: std.mem.Allocator, method: []const u8, url: []const u8, headers: []const std.http.Header, payload: []const u8) !Stream {
    const io = io_mod.getIo();
    const payload_path = try writePayload(alloc, payload);
    errdefer {
        std.Io.Dir.deleteFileAbsolute(io, payload_path) catch {};
        alloc.free(payload_path);
    }

    var env = try callEnv(alloc, method, url, headers, payload_path);
    defer env.deinit();
    const script = try callScript(alloc, method, headers, true);
    defer alloc.free(script);

    var child = try std.process.spawn(io, .{
        .argv = &.{ "/bin/sh", "-c", script },
        .environ_map = &env,
        .stdout = .pipe,
        .stderr = .ignore,
    });
    errdefer child.kill(io);

    const buffer = try alloc.alloc(u8, stream_buffer_bytes);
    errdefer alloc.free(buffer);
    var stream: Stream = .{
        .alloc = alloc,
        .child = child,
        .payload_path = payload_path,
        .buffer = buffer,
        .file_reader = undefined,
        .status = undefined,
    };
    stream.file_reader = std.Io.File.readerStreaming(child.stdout.?, io, buffer);
    stream.status = try readStatus(&stream.file_reader.interface);
    return stream;
}

fn readStatus(reader: *std.Io.Reader) !std.http.Status {
    while (true) {
        const status_line = try takeLine(reader);
        if (!std.mem.startsWith(u8, status_line, "HTTP/")) return error.CurlFailed;
        var parts = std.mem.tokenizeScalar(u8, status_line, ' ');
        _ = parts.next() orelse return error.CurlFailed;
        const code_text = parts.next() orelse return error.CurlFailed;
        const code = std.fmt.parseInt(u10, code_text, 10) catch return error.CurlFailed;
        const proxy_tunnel = std.mem.find(u8, status_line, "Connection established") != null;
        while (true) {
            const header = try takeLine(reader);
            if (header.len == 0) break;
        }
        if (code >= 100 and code < 200) continue;
        if (proxy_tunnel) continue;
        return @enumFromInt(code);
    }
}

fn takeLine(reader: *std.Io.Reader) ![]const u8 {
    const raw = try reader.takeDelimiterInclusive('\n');
    return std.mem.trimEnd(u8, raw[0 .. raw.len - 1], "\r");
}

fn writePayload(alloc: std.mem.Allocator, payload: []const u8) ![]u8 {
    const io = io_mod.getIo();
    var tmp_name_buf: [64]u8 = undefined;
    const tmp_name = std.fmt.bufPrint(&tmp_name_buf, "fx-curl-{x}.json", .{io_mod.milliTimestamp()}) catch unreachable;
    const payload_path = try std.fmt.allocPrint(alloc, "/tmp/{s}", .{tmp_name});
    errdefer alloc.free(payload_path);
    const file = try std.Io.Dir.createFileAbsolute(io, payload_path, .{});
    defer file.close(io);
    var buffer: [4096]u8 = undefined;
    var writer = file.writer(io, &buffer);
    try writer.interface.writeAll(payload);
    try writer.interface.flush();
    return payload_path;
}

fn callEnv(alloc: std.mem.Allocator, method: []const u8, url: []const u8, headers: []const std.http.Header, payload_path: []const u8) !std.process.Environ.Map {
    var env = std.process.Environ.Map.init(alloc);
    errdefer env.deinit();
    for (proxy_env_names) |name| {
        if (io_mod.getenv(name)) |value| try env.put(name, value);
    }
    try env.put("FX_CURL_URL", url);
    try env.put("FX_CURL_PAYLOAD", payload_path);
    try env.put("FX_CURL_METHOD", method);
    for (headers, 0..) |header, index| {
        const env_name = try std.fmt.allocPrint(alloc, "FX_CURL_H{d}", .{index});
        defer alloc.free(env_name);
        const env_value = try std.fmt.allocPrint(alloc, "{s}: {s}", .{ header.name, header.value });
        defer alloc.free(env_value);
        try env.put(env_name, env_value);
    }
    return env;
}

fn callScript(alloc: std.mem.Allocator, method: []const u8, headers: []const std.http.Header, streaming: bool) ![]u8 {
    var script: std.ArrayList(u8) = .empty;
    errdefer script.deinit(alloc);
    if (streaming) {
        try script.appendSlice(alloc, "curl -sS -N -i -X \"$FX_CURL_METHOD\"");
    } else {
        try script.appendSlice(alloc, "curl -sS -X \"$FX_CURL_METHOD\" -w '\\n%{http_code}'");
    }
    if (std.mem.eql(u8, method, "POST")) try script.appendSlice(alloc, " --data-binary @\"$FX_CURL_PAYLOAD\"");
    for (headers, 0..) |_, index| {
        const env_name = try std.fmt.allocPrint(alloc, "FX_CURL_H{d}", .{index});
        defer alloc.free(env_name);
        try script.appendSlice(alloc, " -H \"$");
        try script.appendSlice(alloc, env_name);
        try script.appendSlice(alloc, "\"");
    }
    try script.appendSlice(alloc, " \"$FX_CURL_URL\"");
    return script.toOwnedSlice(alloc);
}

test "a streamed curl response skips the proxy tunnel and interim headers and reads the final status" {
    var reader = std.Io.Reader.fixed(
        "HTTP/1.1 200 Connection established\r\n\r\n" ++
            "HTTP/1.1 100 Continue\r\n\r\n" ++
            "HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\n\r\n" ++
            "data: first\n\n",
    );
    try std.testing.expectEqual(std.http.Status.ok, try readStatus(&reader));
    var rest: [32]u8 = undefined;
    const got = try reader.readSliceShort(&rest);
    try std.testing.expectEqualStrings("data: first\n\n", rest[0..got]);
}

test "a streamed curl response that is not HTTP is refused" {
    var reader = std.Io.Reader.fixed("not a status line\r\n\r\n");
    try std.testing.expectError(error.CurlFailed, readStatus(&reader));
}
