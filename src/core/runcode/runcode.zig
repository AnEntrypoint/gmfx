const std = @import("std");
const io_mod = @import("../shared/io.zig");
const imports = @import("imports.zig");
const cordis = @import("cordis.zig");
const resolve = @import("resolve.zig");
const host_module = @import("host_module.zig");
const script_args = @import("script_args.zig");
const build_options = @import("build_options");
const wasm_js = @import("wasm_js.zig");

const bootstrap: []const u8 = @embedFile("runcode_bootstrap.js");

pub const default_deadline_ms: u64 = 120_000;
pub const no_deadline_ms: u64 = std.math.maxInt(u64);
const max_console_lines: usize = 200;
const max_console_line_bytes: usize = 512;
const max_console_bytes: usize = 8 * 1024;
const max_read_bytes: usize = 16 * 1024 * 1024;
const max_module_bytes: usize = 4 * 1024 * 1024;

pub const Format = enum { cjs, esm };

pub const Verbs = struct {
    context: *anyopaque,
    catalog: []const u8,
    invoke: *const fn (context: *anyopaque, alloc: std.mem.Allocator, name: []const u8, args_json: []const u8) anyerror![]u8,
    deny_node_io: bool = false,
};

pub const Options = struct {
    format: Format = .cjs,
    deadline_ms: u64 = default_deadline_ms,
    body_path: ?[]const u8 = null,
    root: []const u8,
    verbs: Verbs,
    run_id: ?[]const u8 = null,
};

const Host = extern struct {
    context: ?*anyopaque,
    call: *const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, c_ulonglong) callconv(.c) ?[*:0]u8,
    sink: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    embedded: *const fn (?*anyopaque, [*:0]const u8, *usize) callconv(.c) ?[*]const u8,
};

const edge_prelude = @embedFile("edge_run_prelude.js");

extern fn fx_runcode_execute_edge(
    prelude: [*:0]const u8,
    bootstrap_source: [*]const u8,
    bootstrap_length: usize,
    verbs: [*:0]const u8,
    root: [*:0]const u8,
    source: [*]const u8,
    source_length: usize,
    source_name: [*:0]const u8,
    is_module: c_int,
    budget_ms: c_ulonglong,
    deny_node_io: c_int,
    context: ?*anyopaque,
    call: *const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, c_ulonglong) callconv(.c) ?[*:0]u8,
    sink: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    embedded: *const fn (?*anyopaque, [*:0]const u8, *usize) callconv(.c) ?[*]const u8,
    out_value: *?[*:0]u8,
    out_error: *?[*:0]u8,
    out_exit_code: *c_int,
) c_int;

extern fn fx_edge_run_entry(
    prelude: [*:0]const u8,
    bootstrap_source: [*]const u8,
    bootstrap_length: usize,
    verbs: [*:0]const u8,
    root: [*:0]const u8,
    entry: [*:0]const u8,
    script_argc: c_int,
    script_argv: [*]const [*:0]const u8,
    context: ?*anyopaque,
    call: *const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, c_ulonglong) callconv(.c) ?[*:0]u8,
    sink: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    embedded: *const fn (?*anyopaque, [*:0]const u8, *usize) callconv(.c) ?[*]const u8,
) c_int;

pub fn runEntry(alloc: std.mem.Allocator, root: []const u8, entry: []const u8, entry_args: []const []const u8, verbs: Verbs) !u8 {
    if (comptime !build_options.edgejs) return error.NoJavaScriptEngine;
    try script_args.set(alloc, entry, entry_args);
    var session: Session = .{ .alloc = alloc, .verbs = verbs, .root = root };
    defer session.console.deinit(alloc);
    defer session.journal_text.deinit(alloc);
    const catalog = try dupeZ(alloc, verbs.catalog);
    defer alloc.free(catalog);
    const root_z = try dupeZ(alloc, root);
    defer alloc.free(root_z);
    const entry_z = try dupeZ(alloc, entry);
    defer alloc.free(entry_z);
    var owned: std.ArrayList([:0]u8) = .empty;
    defer {
        for (owned.items) |item| alloc.free(item);
        owned.deinit(alloc);
    }
    var argv: std.ArrayList([*:0]const u8) = .empty;
    defer argv.deinit(alloc);
    for (entry_args) |arg| {
        const copy = try dupeZ(alloc, arg);
        try owned.append(alloc, copy);
        try argv.append(alloc, copy.ptr);
    }
    const host: Host = .{ .context = @ptrCast(&session), .call = callHost, .sink = sinkText, .embedded = embeddedSource };
    const code = fx_edge_run_entry(edge_prelude, bootstrap.ptr, bootstrap.len, catalog.ptr, root_z.ptr, entry_z.ptr, @intCast(argv.items.len), argv.items.ptr, host.context, host.call, host.sink, host.embedded);
    return @intCast(code & 0xff);
}

var wasm_sessions: [16]?*Session = @splat(null);
var wasm_pending_reply: ?[]u8 = null;

fn wasmHandleFor(session: *Session) ?u32 {
    for (&wasm_sessions, 0..) |*slot, index| {
        if (slot.* == null) {
            slot.* = session;
            return @intCast(index);
        }
    }
    return null;
}

fn wasmHandleRelease(handle: u32) void {
    if (handle < wasm_sessions.len) wasm_sessions[handle] = null;
}

pub fn wasmVerbCall(handle: u32, name: []const u8, args: []const u8, out: []u8) i32 {
    if (handle >= wasm_sessions.len) return -1;
    const session = wasm_sessions[handle] orelse return -1;
    const alloc = std.heap.c_allocator;
    const name_z = dupeZ(alloc, name) catch return -1;
    defer alloc.free(name_z);
    const args_z = dupeZ(alloc, args) catch return -1;
    defer alloc.free(args_z);
    const reply = session.dispatch(name_z, args_z, std.math.maxInt(u32)) catch |err| (replyError(alloc, @errorName(err)) catch return -1);
    if (wasm_pending_reply) |old| alloc.free(old);
    wasm_pending_reply = null;
    if (reply.len > out.len) {
        wasm_pending_reply = reply;
        return @intCast(reply.len);
    }
    @memcpy(out[0..reply.len], reply);
    alloc.free(reply);
    return @intCast(reply.len);
}

pub fn wasmVerbReplyRead(offset: usize, out: []u8) i32 {
    const pending = wasm_pending_reply orelse return -1;
    if (offset > pending.len) return -1;
    const count = @min(out.len, pending.len - offset);
    @memcpy(out[0..count], pending[offset .. offset + count]);
    return @intCast(count);
}

pub fn wasmVerbReplyRelease() void {
    if (wasm_pending_reply) |pending| std.heap.c_allocator.free(pending);
    wasm_pending_reply = null;
}

pub const Outcome = struct {
    ok: bool,
    text: []u8,
    console: []u8,
    console_dropped: usize,
    exit_code: ?u8 = null,

    pub fn deinit(self: Outcome, alloc: std.mem.Allocator) void {
        alloc.free(self.text);
        alloc.free(self.console);
    }
};

const JournalRecord = struct {
    seq: usize,
    verb: []const u8,
    args: []const u8,
    reply: []const u8,
};

const max_journal_bytes = 64 * 1024 * 1024;

const Session = struct {
    alloc: std.mem.Allocator,
    verbs: Verbs,
    root: []const u8,
    journal_path: ?[]const u8 = null,
    journal_text: std.ArrayList(u8) = .empty,
    seq: usize = 0,
    console: std.ArrayList(u8) = .empty,
    lines: usize = 0,
    bytes: usize = 0,
    dropped: usize = 0,

    fn appendLine(self: *Session, text: []const u8) void {
        const line = text[0..@min(text.len, max_console_line_bytes)];
        if (self.lines >= max_console_lines or self.bytes + line.len > max_console_bytes) {
            self.dropped += 1;
            return;
        }
        self.console.appendSlice(self.alloc, line) catch {
            self.dropped += 1;
            return;
        };
        self.console.append(self.alloc, '\n') catch {
            self.dropped += 1;
            return;
        };
        self.lines += 1;
        self.bytes += line.len;
    }

    fn dispatch(self: *Session, name: []const u8, args_json: []const u8, remaining_ms: u64) ![]u8 {
        if (std.mem.eql(u8, name, "fx.read_text")) return readTextReply(self.alloc, self.root, args_json);
        if (std.mem.eql(u8, name, "fx.resolve")) return resolve.reply(self.alloc, args_json);
        if (self.journal_path != null) {
            self.seq += 1;
            if (try self.replay(name, args_json)) |reply| return reply;
        }
        if (remaining_ms == 0) return replyError(self.alloc, "the body passed its JavaScript deadline before this call");
        const bounded = try clampTimeout(self.alloc, name, args_json, remaining_ms);
        defer self.alloc.free(bounded);
        const reply = try self.verbs.invoke(self.verbs.context, self.alloc, name, bounded);
        if (self.journal_path != null) try self.record(name, args_json, reply);
        return reply;
    }

    fn replay(self: *Session, name: []const u8, args_json: []const u8) !?[]u8 {
        var lines = std.mem.splitScalar(u8, self.journal_text.items, '\n');
        while (lines.next()) |line| {
            if (line.len == 0) continue;
            var parsed = try std.json.parseFromSlice(JournalRecord, self.alloc, line, .{ .ignore_unknown_fields = true });
            defer parsed.deinit();
            if (parsed.value.seq != self.seq) continue;
            if (!std.mem.eql(u8, parsed.value.verb, name) or !std.mem.eql(u8, parsed.value.args, args_json)) {
                return try replyError(self.alloc, "the resumed run made a different inner call than its journal");
            }
            return try self.alloc.dupe(u8, parsed.value.reply);
        }
        return null;
    }

    fn record(self: *Session, name: []const u8, args_json: []const u8, reply: []const u8) !void {
        var writer: std.Io.Writer.Allocating = .init(self.alloc);
        defer writer.deinit();
        try std.json.Stringify.value(JournalRecord{ .seq = self.seq, .verb = name, .args = args_json, .reply = reply }, .{}, &writer.writer);
        try self.journal_text.appendSlice(self.alloc, writer.written());
        try self.journal_text.append(self.alloc, '\n');
        const path = self.journal_path orelse return;
        try std.Io.Dir.cwd().createDirPath(io_mod.getIo(), std.fs.path.dirname(path) orelse ".");
        var file = try std.Io.Dir.cwd().createFile(io_mod.getIo(), path, .{ .truncate = true });
        defer file.close(io_mod.getIo());
        try file.writeStreamingAll(io_mod.getIo(), self.journal_text.items);
    }
};

fn sinkText(context: ?*anyopaque, text: [*]const u8, length: usize) callconv(.c) void {
    const session: *Session = @ptrCast(@alignCast(context.?));
    session.appendLine(text[0..length]);
}

fn callHost(context: ?*anyopaque, name: [*:0]const u8, args: [*:0]const u8, remaining_ms: c_ulonglong) callconv(.c) ?[*:0]u8 {
    const session: *Session = @ptrCast(@alignCast(context.?));
    const reply = session.dispatch(std.mem.span(name), std.mem.span(args), remaining_ms) catch |err| blk: {
        break :blk replyError(session.alloc, @errorName(err)) catch return null;
    };
    defer session.alloc.free(reply);
    return dupeZ(std.heap.c_allocator, reply) catch null;
}

fn embeddedSource(context: ?*anyopaque, name: [*:0]const u8, length: *usize) callconv(.c) ?[*]const u8 {
    _ = context;
    const module_name = std.mem.span(name);
    const embedded = if (std.mem.startsWith(u8, module_name, cordis.prefix)) cordis.source(module_name[cordis.prefix.len..]) else host_module.source(module_name);
    const source = embedded orelse return null;
    length.* = source.len;
    return source.ptr;
}

fn dupeZ(alloc: std.mem.Allocator, text: []const u8) ![:0]u8 {
    const owned = try alloc.allocSentinel(u8, text.len, 0);
    @memcpy(owned[0..text.len], text);
    return owned;
}

fn replyError(alloc: std.mem.Allocator, message: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    defer out.deinit();
    try out.writer.writeAll("{\"ok\":false,\"error\":");
    try std.json.Stringify.value(message, .{}, &out.writer);
    try out.writer.writeByte('}');
    return out.toOwnedSlice();
}

fn readTextReply(alloc: std.mem.Allocator, root: []const u8, args_json: []const u8) ![]u8 {
    const Args = struct { path: []const u8 };
    var parsed = std.json.parseFromSlice(Args, alloc, args_json, .{ .ignore_unknown_fields = true }) catch return replyError(alloc, "fx.read_text needs a path");
    defer parsed.deinit();
    const path = if (std.fs.path.isAbsolute(parsed.value.path))
        try alloc.dupe(u8, parsed.value.path)
    else
        try std.fs.path.join(alloc, &.{ root, parsed.value.path });
    defer alloc.free(path);
    var file = std.Io.Dir.openFileAbsolute(io_mod.getIo(), path, .{}) catch {
        return alloc.dupe(u8, "{\"ok\":false,\"missing\":true}");
    };
    defer file.close(io_mod.getIo());
    const text = io_mod.readFileToEnd(alloc, &file, max_module_bytes) catch {
        return alloc.dupe(u8, "{\"ok\":false,\"missing\":true}");
    };
    defer alloc.free(text);
    script_args.blankShebang(text);
    var out: std.Io.Writer.Allocating = .init(alloc);
    defer out.deinit();
    try out.writer.writeAll("{\"ok\":true,\"text\":");
    try std.json.Stringify.value(text, .{}, &out.writer);
    try out.writer.writeByte('}');
    return out.toOwnedSlice();
}

fn clampTimeout(alloc: std.mem.Allocator, name: []const u8, args_json: []const u8, remaining_ms: u64) ![]u8 {
    if (remaining_ms == no_deadline_ms) return alloc.dupe(u8, args_json);
    const seconds_key: ?[]const u8 = if (std.mem.eql(u8, name, "Bash")) "timeout" else null;
    const ms_key: ?[]const u8 = if (std.mem.eql(u8, name, "run_command")) "timeout_ms" else null;
    if (seconds_key == null and ms_key == null) return alloc.dupe(u8, args_json);
    var parsed = std.json.parseFromSlice(std.json.Value, alloc, args_json, .{}) catch return alloc.dupe(u8, args_json);
    defer parsed.deinit();
    if (parsed.value != .object) return alloc.dupe(u8, args_json);
    const cap: i64 = if (seconds_key) |_| @intCast(@max(@as(u64, 1), remaining_ms / 1000)) else @intCast(remaining_ms);
    const key = seconds_key orelse ms_key.?;
    const current: ?i64 = if (parsed.value.object.get(key)) |value| switch (value) {
        .integer => |n| n,
        else => null,
    } else null;
    if (current != null and current.? <= cap) return alloc.dupe(u8, args_json);
    try parsed.value.object.put(parsed.arena.allocator(), key, .{ .integer = cap });
    var out: std.Io.Writer.Allocating = .init(alloc);
    defer out.deinit();
    try std.json.Stringify.value(parsed.value, .{}, &out.writer);
    return out.toOwnedSlice();
}

test "FetchURL keeps the timeout the model gave so the tool can refuse it, while Bash still clamps" {
    const alloc = std.testing.allocator;
    const fetch = try clampTimeout(alloc, "FetchURL", "{\"url\":\"https://example.com\",\"timeout\":600}", 120_000);
    defer alloc.free(fetch);
    try std.testing.expectEqualStrings("{\"url\":\"https://example.com\",\"timeout\":600}", fetch);
    const bash = try clampTimeout(alloc, "Bash", "{\"command\":\"true\",\"timeout\":600}", 120_000);
    defer alloc.free(bash);
    try std.testing.expect(std.mem.indexOf(u8, bash, "\"timeout\":120") != null);
}

fn wrapBody(alloc: std.mem.Allocator, body: []const u8, format: Format) ![:0]u8 {
    switch (format) {
        .cjs => return std.fmt.allocPrintSentinel(alloc, "(async function body(gm, require, tjs) {{{s}\n}})", .{body}, 0),
        .esm => {
            const hoisted = try imports.hoist(alloc, body);
            defer hoisted.deinit(alloc);
            return std.fmt.allocPrintSentinel(alloc, "{s}export default async function body(gm, require, tjs) {{{s}\n}}\n", .{ hoisted.imports, hoisted.code }, 0);
        },
    }
}

fn openJournal(alloc: std.mem.Allocator, session: *Session, root: []const u8, run_id: []const u8) !void {
    const file_name = try std.fmt.allocPrint(alloc, "{s}.jsonl", .{run_id});
    defer alloc.free(file_name);
    const path = try std.fs.path.join(alloc, &.{ root, ".fx", "runs", file_name });
    session.journal_path = path;
    var existing = std.Io.Dir.cwd().openFile(io_mod.getIo(), path, .{}) catch return;
    defer existing.close(io_mod.getIo());
    const text = try io_mod.readFileToEnd(alloc, &existing, max_journal_bytes);
    defer alloc.free(text);
    try session.journal_text.appendSlice(alloc, text);
}

fn executeOnPage(alloc: std.mem.Allocator, session: *Session, source: []const u8, source_name: []const u8, catalog: []const u8, root: []const u8, options: Options) !Outcome {
    if (!wasm_js.available()) return error.NoJavaScriptEngine;
    const handle = wasmHandleFor(session) orelse return error.NoJavaScriptEngine;
    defer wasmHandleRelease(handle);
    const request = try wasm_js.requestJson(alloc, .{
        .run_id = options.run_id orelse "",
        .prelude = edge_prelude,
        .bootstrap = bootstrap,
        .verbs = catalog,
        .root = root,
        .source = source,
        .source_name = source_name,
        .is_module = options.format == .esm,
        .budget_ms = options.deadline_ms,
        .deny_node_io = options.verbs.deny_node_io,
        .handle = handle,
    });
    defer alloc.free(request);
    const text = wasm_js.run(alloc, request) catch |err| switch (err) {
        error.NoEngine => return error.NoJavaScriptEngine,
        else => return err,
    };
    defer alloc.free(text);
    var parsed = try wasm_js.parseReport(alloc, text);
    defer parsed.deinit();
    const report = parsed.value;
    try session.console.appendSlice(alloc, report.console);
    const console = try alloc.dupe(u8, session.console.items);
    errdefer alloc.free(console);
    const ok = report.@"error" == null;
    const body_text = try alloc.dupe(u8, if (ok) (report.value orelse "null") else report.@"error".?);
    return .{ .ok = ok, .text = body_text, .console = console, .console_dropped = session.dropped, .exit_code = if (report.exit_code >= 0) @as(u8, @intCast(report.exit_code & 0xff)) else null };
}

pub fn execute(alloc: std.mem.Allocator, body: []const u8, options: Options) !Outcome {
    var session: Session = .{ .alloc = alloc, .verbs = options.verbs, .root = options.root };
    defer session.console.deinit(alloc);
    defer session.journal_text.deinit(alloc);
    if (options.run_id) |run_id| try openJournal(alloc, &session, options.root, run_id);
    defer if (session.journal_path) |path| alloc.free(path);
    const source = try wrapBody(alloc, body, options.format);
    defer alloc.free(source);
    const catalog = try dupeZ(alloc, options.verbs.catalog);
    defer alloc.free(catalog);
    const root = try dupeZ(alloc, options.root);
    defer alloc.free(root);
    const source_name = try dupeZ(alloc, options.body_path orelse "<body>");
    defer alloc.free(source_name);
    const host: Host = .{ .context = @ptrCast(&session), .call = callHost, .sink = sinkText, .embedded = embeddedSource };
    var value: ?[*:0]u8 = null;
    var error_text: ?[*:0]u8 = null;
    var exit_code: c_int = -1;
    if (comptime wasm_js.is_wasm) return executeOnPage(alloc, &session, source, source_name, catalog, root, options);
    if (comptime !build_options.edgejs) return error.NoJavaScriptEngine;
    const status = fx_runcode_execute_edge(edge_prelude, bootstrap.ptr, bootstrap.len, catalog.ptr, root.ptr, source.ptr, source.len, source_name.ptr, @intFromBool(options.format == .esm), options.deadline_ms, @intFromBool(options.verbs.deny_node_io), host.context, host.call, host.sink, host.embedded, &value, &error_text, &exit_code);
    defer if (value) |text| std.c.free(@ptrCast(text));
    defer if (error_text) |text| std.c.free(@ptrCast(text));
    const console = try alloc.dupe(u8, session.console.items);
    errdefer alloc.free(console);
    const text = if (status == 0)
        try alloc.dupe(u8, if (value) |v| std.mem.span(v) else "null")
    else
        try alloc.dupe(u8, if (error_text) |e| std.mem.span(e) else "unknown error");
    return .{ .ok = status == 0, .text = text, .console = console, .console_dropped = session.dropped, .exit_code = if (exit_code >= 0) @as(u8, @intCast(exit_code & 0xff)) else null };
}

pub fn reportJson(alloc: std.mem.Allocator, outcome: Outcome, notice: ?[]const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    defer out.deinit();
    if (outcome.ok) {
        try out.writer.writeAll("{\"ok\":true,\"value\":");
        try out.writer.writeAll(outcome.text);
    } else {
        try out.writer.writeAll("{\"ok\":false,\"error\":");
        try std.json.Stringify.value(outcome.text, .{}, &out.writer);
    }
    try out.writer.writeAll(",\"console\":");
    try std.json.Stringify.value(outcome.console, .{}, &out.writer);
    try out.writer.print(",\"console_dropped\":{d}", .{outcome.console_dropped});
    if (notice) |text| {
        try out.writer.writeAll(",\"notice\":");
        try std.json.Stringify.value(text, .{}, &out.writer);
    }
    try out.writer.writeByte('}');
    return out.toOwnedSlice();
}

pub const CliOptions = struct {
    file: []const u8,
    deadline_ms: u64 = default_deadline_ms,
    format: Format = .cjs,
    run_id: ?[]const u8 = null,
    background: bool = false,
    task_output: ?[]const u8 = null,
    task_file: ?[]const u8 = null,
    script_args: []const []const u8 = &.{},
};

pub fn parseCliArgs(args: []const []const u8) !CliOptions {
    var file_path: ?[]const u8 = null;
    var format_given = false;
    var options: CliOptions = .{ .file = "" };
    var index: usize = 0;
    while (index < args.len) : (index += 1) {
        const arg = args[index];
        if (std.mem.eql(u8, arg, "--")) {
            options.script_args = args[index + 1 ..];
            break;
        } else if (std.mem.eql(u8, arg, "--file") and index + 1 < args.len) {
            index += 1;
            file_path = args[index];
        } else if (std.mem.eql(u8, arg, "--deadline-ms") and index + 1 < args.len) {
            index += 1;
            options.deadline_ms = try std.fmt.parseInt(u64, args[index], 10);
        } else if (std.mem.eql(u8, arg, "--background")) {
            options.background = true;
        } else if (std.mem.eql(u8, arg, "--task-output") and index + 1 < args.len) {
            index += 1;
            options.task_output = args[index];
        } else if (std.mem.eql(u8, arg, "--task-file") and index + 1 < args.len) {
            index += 1;
            options.task_file = args[index];
        } else if (std.mem.eql(u8, arg, "--run-id") and index + 1 < args.len) {
            index += 1;
            options.run_id = args[index];
        } else if (std.mem.eql(u8, arg, "--format") and index + 1 < args.len) {
            index += 1;
            format_given = true;
            options.format = if (std.mem.eql(u8, args[index], "esm")) .esm else .cjs;
        } else if (file_path == null and !std.mem.startsWith(u8, arg, "--")) {
            file_path = arg;
        } else {
            return error.UsageRunCode;
        }
    }
    options.file = file_path orelse if (options.task_output != null) "" else return error.UsageRunCode;
    if (!format_given and std.mem.endsWith(u8, options.file, ".mjs")) options.format = .esm;
    return options;
}

const deadline_text = "passed its JavaScript deadline";
const max_background_deadline_ms: u64 = 3_600_000;

fn taskPath(alloc: std.mem.Allocator, task: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc, ".fx/tasks/{s}.json", .{task});
}

fn writeTask(alloc: std.mem.Allocator, task: []const u8, report: []const u8) !void {
    try std.Io.Dir.cwd().createDirPath(io_mod.getIo(), ".fx/tasks");
    const path = try taskPath(alloc, task);
    defer alloc.free(path);
    var file = try std.Io.Dir.cwd().createFile(io_mod.getIo(), path, .{ .truncate = true });
    defer file.close(io_mod.getIo());
    try file.writeStreamingAll(io_mod.getIo(), report);
}

fn printTask(alloc: std.mem.Allocator, task: []const u8) !u8 {
    const path = try taskPath(alloc, task);
    defer alloc.free(path);
    var file = std.Io.Dir.cwd().openFile(io_mod.getIo(), path, .{}) catch {
        const running = try std.fmt.allocPrint(alloc, "{{\"ok\":true,\"status\":\"running\",\"task\":\"{s}\"}}\n", .{task});
        defer alloc.free(running);
        try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), running);
        return 0;
    };
    defer file.close(io_mod.getIo());
    const text = try io_mod.readFileToEnd(alloc, &file, max_journal_bytes);
    defer alloc.free(text);
    try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), text);
    try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), "\n");
    return 0;
}

fn startBackground(alloc: std.mem.Allocator, absolute: []const u8, task: []const u8) !void {
    const exe = try std.process.executablePathAlloc(io_mod.getIo(), alloc);
    defer alloc.free(exe);
    const deadline = try std.fmt.allocPrint(alloc, "{d}", .{max_background_deadline_ms});
    defer alloc.free(deadline);
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(alloc);
    try argv.appendSlice(alloc, &.{ exe, "js", "--run-id", task, "--deadline-ms", deadline, "--task-file", task, absolute });
    _ = try std.process.spawn(io_mod.getIo(), .{
        .argv = argv.items,
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    });
}

pub fn writeReport(alloc: std.mem.Allocator, outcome: Outcome) !void {
    const report = try reportJson(alloc, outcome, null);
    defer alloc.free(report);
    try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), report);
    try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), "\n");
}

pub fn runCommand(alloc: std.mem.Allocator, args: []const []const u8, verbs: Verbs) !u8 {
    const cli = try parseCliArgs(args);
    if (cli.task_output) |task| return printTask(alloc, task);
    const absolute = try io_mod.realpathAlloc(alloc, cli.file);
    defer alloc.free(absolute);
    var file = try std.Io.Dir.openFileAbsolute(io_mod.getIo(), absolute, .{});
    defer file.close(io_mod.getIo());
    const body = try io_mod.readFileToEnd(alloc, &file, max_read_bytes);
    defer alloc.free(body);
    script_args.blankShebang(body);
    const root = std.fs.path.dirname(absolute) orelse "/";
    try script_args.set(alloc, absolute, cli.script_args);
    const outcome = try execute(alloc, body, .{ .format = cli.format, .deadline_ms = cli.deadline_ms, .body_path = absolute, .root = root, .verbs = verbs, .run_id = cli.run_id });
    defer outcome.deinit(alloc);
    const report = try reportJson(alloc, outcome, null);
    defer alloc.free(report);
    if (!outcome.ok and cli.background and std.mem.indexOf(u8, outcome.text, deadline_text) != null) {
        const task = cli.run_id orelse return error.BackgroundNeedsRunId;
        try startBackground(alloc, absolute, task);
        const line = try std.fmt.allocPrint(alloc, "{{\"ok\":true,\"status\":\"background\",\"task\":\"{s}\"}}\n", .{task});
        defer alloc.free(line);
        try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), line);
        return 0;
    }
    if (cli.task_file) |task| try writeTask(alloc, task, report);
    try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), report);
    try std.Io.File.stdout().writeStreamingAll(io_mod.getIo(), "\n");
    return if (outcome.exit_code) |code| code else if (outcome.ok) 0 else 1;
}

test "arguments after -- reach the script and are not parsed as flags" {
    const parsed = try parseCliArgs(&.{ "main.mjs", "--", "web", "--format", "x" });
    try std.testing.expectEqualStrings("main.mjs", parsed.file);
    try std.testing.expectEqual(@as(usize, 3), parsed.script_args.len);
    try std.testing.expectEqualStrings("web", parsed.script_args[0]);
    try std.testing.expectEqual(Format.esm, parsed.format);
}

test "fx js takes the file as its first argument and keeps the run-code flags" {
    const short = try parseCliArgs(&.{ "body.cjs", "--deadline-ms", "250" });
    try std.testing.expectEqualStrings("body.cjs", short.file);
    try std.testing.expectEqual(@as(u64, 250), short.deadline_ms);
    try std.testing.expectEqual(Format.cjs, short.format);
    const long = try parseCliArgs(&.{ "--file", "body.cjs" });
    try std.testing.expectEqualStrings("body.cjs", long.file);
}

test "a .mjs file runs as esm unless the format is given, and a second file or no file is a usage error" {
    try std.testing.expectEqual(Format.esm, (try parseCliArgs(&.{"main.mjs"})).format);
    try std.testing.expectEqual(Format.cjs, (try parseCliArgs(&.{ "main.mjs", "--format", "cjs" })).format);
    try std.testing.expectError(error.UsageRunCode, parseCliArgs(&.{ "a.mjs", "b.mjs" }));
    try std.testing.expectError(error.UsageRunCode, parseCliArgs(&.{"--deadline-ms"}));
    try std.testing.expectError(error.UsageRunCode, parseCliArgs(&.{}));
}

test "the wrapped body ends in a NUL byte past its length, so the engine's lexer never reads beyond it" {
    const cjs = try wrapBody(std.testing.allocator, "return 1;", .cjs);
    defer std.testing.allocator.free(cjs);
    try std.testing.expectEqual(@as(u8, 0), cjs[cjs.len]);
    const esm = try wrapBody(std.testing.allocator, "return 1;", .esm);
    defer std.testing.allocator.free(esm);
    try std.testing.expectEqual(@as(u8, 0), esm[esm.len]);
}
