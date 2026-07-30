// tests/main.zig — Zig unit + integration tests for block_request
const std = @import("std");
const testing = std.testing;

// Zig API
const req_api   = @import("block_request").api;
const req_types = @import("block_request").types;

const RequestManager = req_api.RequestManager;
const RequestBuffer  = req_types.RequestBuffer;
const Request        = req_types.Request;

const NAME_WIN   = 0x100;
const NS_MAIN    = 0x200;
const OWNER_HOST = 0x300;

fn makeTestManager(allocator: std.mem.Allocator, num_buffers: usize, slots_per_buf: usize) !struct {
    mgr: RequestManager,
    buffers: []RequestBuffer,
    raw_memory: []u8,
} {
    const buffers = try allocator.alloc(RequestBuffer, num_buffers);
    @memset(std.mem.sliceAsBytes(buffers), 0);

    const bytes_per_buf = 2 * slots_per_buf * @sizeOf(Request);
    const raw_mem = try allocator.alloc(u8, num_buffers * bytes_per_buf);
    @memset(raw_mem, 0);

    for (buffers, 0..) |*b, i| {
        b.* = RequestBuffer{
            .name = 0,
            .namespace = 0,
            .ptr_base = @intCast(i * bytes_per_buf),
            .max_slots = @intCast(slots_per_buf),
        };
    }

    return .{
        .mgr = RequestManager.init(buffers, raw_mem),
        .buffers = buffers,
        .raw_memory = raw_mem,
    };
}

test "push, lock swap and pop int64" {
    const setup = try makeTestManager(testing.allocator, 2, 10);
    defer testing.allocator.free(setup.buffers);
    defer testing.allocator.free(setup.raw_memory);
    var mgr = setup.mgr;

    var w = try mgr.pushRequest(NAME_WIN, NS_MAIN, 10);
    try w.pushInt64(-12345);
    w.commit();

    try mgr.lockBuffer(NAME_WIN, NS_MAIN, OWNER_HOST);
    defer mgr.unlockBuffer(NAME_WIN, NS_MAIN, OWNER_HOST);

    const count = try mgr.getRequestCount(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u32, 1), count);

    var r = try mgr.popRequest(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u64, 10), r.getCommand());
    const val = try r.popInt64();
    try testing.expectEqual(@as(i64, -12345), val);
}

test "double buffering swap behavior" {
    const setup = try makeTestManager(testing.allocator, 2, 10);
    defer testing.allocator.free(setup.buffers);
    defer testing.allocator.free(setup.raw_memory);
    var mgr = setup.mgr;

    // Batch 1: Push 2 requests
    var w1 = try mgr.pushRequest(NAME_WIN, NS_MAIN, 101);
    try w1.pushFloat(1.23);
    w1.commit();

    var w2 = try mgr.pushRequest(NAME_WIN, NS_MAIN, 102);
    try w2.pushString("batch1");
    w2.commit();

    // Lock -> SWAP
    try mgr.lockBuffer(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u32, 2), try mgr.getRequestCount(NAME_WIN, NS_MAIN, OWNER_HOST));

    // Batch 2: Push while reading Batch 1
    var w3 = try mgr.pushRequest(NAME_WIN, NS_MAIN, 201);
    try w3.pushInt64(999);
    w3.commit();

    // Consumer reads Batch 1
    var r1 = try mgr.popRequest(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u64, 101), r1.getCommand());
    try testing.expectApproxEqAbs(@as(f64, 1.23), try r1.popFloat(), 1e-6);

    var r2 = try mgr.popRequest(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u64, 102), r2.getCommand());
    try testing.expectEqualStrings("batch1", try r2.popString());

    mgr.unlockBuffer(NAME_WIN, NS_MAIN, OWNER_HOST);

    // Lock -> SWAP (Batch 2 moves to front)
    try mgr.lockBuffer(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u32, 1), try mgr.getRequestCount(NAME_WIN, NS_MAIN, OWNER_HOST));

    var r3 = try mgr.popRequest(NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expectEqual(@as(u64, 201), r3.getCommand());
    try testing.expectEqual(@as(i64, 999), try r3.popInt64());

    mgr.unlockBuffer(NAME_WIN, NS_MAIN, OWNER_HOST);
}

// C-ABI tests via @cImport
const c = @cImport({
    @cInclude("block/request/api.h");
});

test "C-ABI: roundtrip via handles" {
    const mgr = c.request_manager_init(4, 10) orelse return error.ManagerInitFailed;
    defer c.request_manager_deinit(mgr);

    const handle_w = c.request_push_begin(mgr, NAME_WIN, NS_MAIN, 50);
    try testing.expect(handle_w != null);

    try testing.expectEqual(c.RequestSuccess, c.request_push_int64(handle_w, 42));
    try testing.expectEqual(c.RequestSuccess, c.request_push_float(handle_w, 2.718));
    try testing.expectEqual(c.RequestSuccess, c.request_push_commit(handle_w));

    try testing.expectEqual(c.RequestSuccess, c.request_lock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST));
    defer c.request_unlock(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);

    try testing.expectEqual(@as(u32, 1), c.request_count(mgr, NAME_WIN, NS_MAIN, OWNER_HOST));

    const handle_r = c.request_pop_begin(mgr, NAME_WIN, NS_MAIN, OWNER_HOST);
    try testing.expect(handle_r != null);
    try testing.expectEqual(@as(u64, 50), c.request_get_command(handle_r));

    var v_int: i64 = 0;
    try testing.expectEqual(c.RequestSuccess, c.request_pop_int64(handle_r, &v_int));
    try testing.expectEqual(@as(i64, 42), v_int);

    var v_flt: f64 = 0.0;
    try testing.expectEqual(c.RequestSuccess, c.request_pop_float(handle_r, &v_flt));
    try testing.expectApproxEqAbs(@as(f64, 2.718), v_flt, 1e-6);
}
