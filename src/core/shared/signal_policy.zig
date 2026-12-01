const std = @import("std");
const builtin = @import("builtin");

const grace_seconds: c_uint = 5;
const verb_capacity = 64;

var last_verb_buf: [verb_capacity]u8 = undefined;
var last_verb_len: usize = 0;
var host_calls: usize = 0;

pub fn recordHostVerb(name: []const u8) void {
    host_calls +%= 1;
    const len = @min(name.len, verb_capacity);
    @memcpy(last_verb_buf[0..len], name[0..len]);
    last_verb_len = len;
}

pub fn armForceExit() void {
    _ = std.c.alarm(grace_seconds);
}

pub fn cancelForceExit() void {
    _ = std.c.alarm(0);
}

pub fn install() void {
    if (builtin.os.tag != .linux) return;
    if (std.c.getenv("FX_SPIN_DUMP") != null) {
        const dump: std.posix.Sigaction = .{
            .handler = .{ .sigaction = dumpState },
            .mask = std.posix.sigemptyset(),
            .flags = std.posix.SA.SIGINFO,
        };
        std.posix.sigaction(std.posix.SIG.USR1, &dump, null);
        std.posix.sigaction(std.posix.SIG.ABRT, &dump, null);
    }
    installUnlessIgnored(std.posix.SIG.INT, terminate);
    installUnlessIgnored(std.posix.SIG.TERM, terminate);
    installUnlessIgnored(std.posix.SIG.HUP, terminate);
    installUnlessIgnored(std.posix.SIG.ALRM, terminate);
}

fn installUnlessIgnored(sig: std.posix.SIG, handler: std.posix.Sigaction.handler_fn) void {
    const action: std.posix.Sigaction = .{
        .handler = .{ .handler = handler },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    var old: std.posix.Sigaction = undefined;
    std.posix.sigaction(sig, &action, &old);
    if (@intFromPtr(old.handler.handler) == @intFromPtr(std.posix.SIG.IGN)) std.posix.sigaction(sig, &old, null);
}

fn terminate(sig: std.posix.SIG) callconv(.c) void {
    std.c._exit(128 + @as(c_int, @intCast(@backingInt(sig))));
}

fn dumpState(_: std.posix.SIG, _: *const std.posix.siginfo_t, context: ?*anyopaque) callconv(.c) void {
    const native = std.debug.cpu_context.fromPosixSignalContext(context) orelse return;
    const pc = native.getPc();
    var fp = native.getFp();
    writeLine("FX_SPIN pc={x} verb={s} host_calls={d}\n", .{ pc, last_verb_buf[0..last_verb_len], host_calls });
    copyMaps();
    scanStack(stackPointer(native));
    var depth: usize = 0;
    while (depth < 48 and fp != 0 and fp % @alignOf(usize) == 0) : (depth += 1) {
        const frame: *const [2]usize = @ptrFromInt(fp);
        writeLine("FX_SPIN ret={x}\n", .{frame[1]});
        fp = frame[0];
    }
}

fn stackPointer(native: anytype) usize {
    return switch (builtin.cpu.arch) {
        .x86_64 => native.gprs.get(.rsp),
        .aarch64 => native.sp,
        else => 0,
    };
}

fn scanStack(start: usize) void {
    var address = start;
    var index: usize = 0;
    while (index < 256) : (index += 1) {
        const word: *const usize = @ptrFromInt(address);
        if (word.* >= 0x400000 and word.* < 0x10000000) writeLine("FX_SPIN stack={x}\n", .{word.*});
        address += @sizeOf(usize);
    }
}

fn copyMaps() void {
    const fd = std.posix.openat(std.posix.AT.FDCWD, "/proc/self/maps", .{}, 0) catch return;
    defer _ = std.c.close(fd);
    var buf: [4096]u8 = undefined;
    while (true) {
        const count = std.posix.read(fd, &buf) catch return;
        if (count == 0) return;
        _ = std.c.write(2, &buf, count);
    }
}

fn writeLine(comptime fmt: []const u8, args: anytype) void {
    var buf: [256]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, fmt, args) catch return;
    _ = std.c.write(2, text.ptr, text.len);
}
