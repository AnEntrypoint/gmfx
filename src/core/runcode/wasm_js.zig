const std = @import("std");
const builtin = @import("builtin");

pub const is_wasm = builtin.cpu.arch == .wasm32;

const imports = if (is_wasm) struct {
    extern "fx" fn fx_js_available() i32;
    extern "fx" fn fx_js_run(req_ptr: [*]const u8, req_len: usize, out_ptr: [*]u8, out_cap: usize, status_ptr: *u8) i32;
    extern "fx" fn fx_js_result_read(offset: usize, ptr: [*]u8, cap: usize) i32;
    extern "fx" fn fx_js_result_release() void;
} else struct {};

pub const Request = struct {
    run_id: []const u8,
    prelude: []const u8,
    bootstrap: []const u8,
    verbs: []const u8,
    root: []const u8,
    source: []const u8,
    source_name: []const u8,
    is_module: bool,
    budget_ms: u64,
    deny_node_io: bool,
    handle: u32,
};

pub const Report = struct {
    value: ?[]const u8 = null,
    @"error": ?[]const u8 = null,
    exit_code: i32 = -1,
    console: []const u8 = "",
};

pub const ReportError = error{ NoEngine, Cancelled, ReportTooLarge, BadReport, EngineFailed, OutOfMemory };

pub fn requestJson(alloc: std.mem.Allocator, request: Request) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    defer out.deinit();
    try std.json.Stringify.value(.{
        .runId = request.run_id,
        .prelude = request.prelude,
        .bootstrap = request.bootstrap,
        .verbs = request.verbs,
        .root = request.root,
        .source = request.source,
        .sourceName = request.source_name,
        .isModule = request.is_module,
        .budgetMs = request.budget_ms,
        .denyNodeIo = request.deny_node_io,
        .handle = request.handle,
    }, .{}, &out.writer);
    return out.toOwnedSlice();
}

pub fn parseReport(alloc: std.mem.Allocator, text: []const u8) ReportError!std.json.Parsed(Report) {
    return std.json.parseFromSlice(Report, alloc, text, .{ .ignore_unknown_fields = true }) catch error.BadReport;
}

pub fn available() bool {
    if (comptime !is_wasm) return false;
    return imports.fx_js_available() != 0;
}

const max_report_bytes: usize = 8 * 1024 * 1024;

pub fn run(alloc: std.mem.Allocator, request_json: []const u8) ReportError![]u8 {
    if (comptime !is_wasm) return error.NoEngine;
    const initial = try alloc.alloc(u8, 64 * 1024);
    var status: u8 = 0;
    const length = imports.fx_js_run(request_json.ptr, request_json.len, initial.ptr, initial.len, &status);
    if (length == -2) {
        alloc.free(initial);
        return error.Cancelled;
    }
    if (length < 0 and length != -3) {
        alloc.free(initial);
        return if (status & 1 != 0) error.EngineFailed else error.NoEngine;
    }
    if (length >= 0 and @as(usize, @intCast(length)) <= initial.len) return alloc.realloc(initial, @intCast(length)) catch initial[0..@intCast(length)];
    defer imports.fx_js_result_release();
    alloc.free(initial);
    const total: usize = if (length < 0) return error.ReportTooLarge else @intCast(length);
    if (total > max_report_bytes) return error.ReportTooLarge;
    const owned = try alloc.alloc(u8, total);
    errdefer alloc.free(owned);
    var offset: usize = 0;
    while (offset < total) {
        const count = imports.fx_js_result_read(offset, owned[offset..].ptr, @min(64 * 1024, total - offset));
        if (count <= 0) return error.BadReport;
        offset += @intCast(count);
    }
    return owned;
}

test "the request carries every field the page prelude reads" {
    const alloc = std.testing.allocator;
    const text = try requestJson(alloc, .{
        .run_id = "r1",
        .prelude = "P",
        .bootstrap = "B",
        .verbs = "[]",
        .root = "/w",
        .source = "return 1",
        .source_name = "<body>",
        .is_module = false,
        .budget_ms = 1500,
        .deny_node_io = true,
        .handle = 3,
    });
    defer alloc.free(text);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, text, .{});
    defer parsed.deinit();
    const object = parsed.value.object;
    for ([_][]const u8{ "runId", "prelude", "bootstrap", "verbs", "root", "source", "sourceName", "isModule", "budgetMs", "denyNodeIo", "handle" }) |key| {
        try std.testing.expect(object.get(key) != null);
    }
    try std.testing.expectEqual(@as(i64, 3), object.get("handle").?.integer);
    try std.testing.expect(object.get("denyNodeIo").?.bool);
}

test "a report maps to a value or an error and keeps the console" {
    const alloc = std.testing.allocator;
    var good = try parseReport(alloc, "{\"value\":\"{\\\"a\\\":1}\",\"console\":\"hi\\n\",\"exit_code\":-1}");
    defer good.deinit();
    try std.testing.expectEqualStrings("{\"a\":1}", good.value.value.?);
    try std.testing.expectEqualStrings("hi\n", good.value.console);
    var bad = try parseReport(alloc, "{\"error\":\"boom\",\"exit_code\":3}");
    defer bad.deinit();
    try std.testing.expectEqualStrings("boom", bad.value.@"error".?);
    try std.testing.expectEqual(@as(i32, 3), bad.value.exit_code);
    try std.testing.expectError(error.BadReport, parseReport(alloc, "not json"));
}
