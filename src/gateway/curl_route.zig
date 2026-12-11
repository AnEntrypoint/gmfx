const std = @import("std");
const http_pool = @import("../core/shared/http_pool.zig");
const io_mod = @import("../core/shared/io.zig");

pub const Response = struct {
    status: std.http.Status,
    body: []u8,
};

const max_response_bytes: usize = 32 * 1024 * 1024;
const proxy_env_names = [_][]const u8{ "HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy", "NO_PROXY", "no_proxy", "PATH", "HOME", "SSL_CERT_FILE", "SSL_CERT_DIR" };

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
    var tmp_name_buf: [64]u8 = undefined;
    const tmp_name = std.fmt.bufPrint(&tmp_name_buf, "fx-curl-{x}.json", .{io_mod.milliTimestamp()}) catch unreachable;
    const payload_path = try std.fmt.allocPrint(alloc, "/tmp/{s}", .{tmp_name});
    defer alloc.free(payload_path);
    {
        const file = try std.Io.Dir.createFileAbsolute(io, payload_path, .{});
        defer file.close(io);
        var buffer: [4096]u8 = undefined;
        var writer = file.writer(io, &buffer);
        try writer.interface.writeAll(payload);
        try writer.interface.flush();
    }
    defer std.Io.Dir.deleteFileAbsolute(io, payload_path) catch {};

    var env = std.process.Environ.Map.init(alloc);
    defer env.deinit();
    for (proxy_env_names) |name| {
        if (io_mod.getenv(name)) |value| try env.put(name, value);
    }
    try env.put("FX_CURL_URL", url);
    try env.put("FX_CURL_PAYLOAD", payload_path);
    try env.put("FX_CURL_METHOD", method);

    var script: std.ArrayList(u8) = .empty;
    defer script.deinit(alloc);
    try script.appendSlice(alloc, "curl -sS -X \"$FX_CURL_METHOD\" -w '\\n%{http_code}'");
    if (std.mem.eql(u8, method, "POST")) try script.appendSlice(alloc, " --data-binary @\"$FX_CURL_PAYLOAD\"");
    for (headers, 0..) |header, index| {
        const env_name = try std.fmt.allocPrint(alloc, "FX_CURL_H{d}", .{index});
        defer alloc.free(env_name);
        const env_value = try std.fmt.allocPrint(alloc, "{s}: {s}", .{ header.name, header.value });
        defer alloc.free(env_value);
        try env.put(env_name, env_value);
        try script.appendSlice(alloc, " -H \"$");
        try script.appendSlice(alloc, env_name);
        try script.appendSlice(alloc, "\"");
    }
    try script.appendSlice(alloc, " \"$FX_CURL_URL\"");

    const result = try std.process.run(alloc, io, .{
        .argv = &.{ "/bin/sh", "-c", script.items },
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
