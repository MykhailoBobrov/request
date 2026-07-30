const std = @import("std");
const api = @import("../api/api.zig");
const types = @import("../api/types.zig");

pub const CError = enum(c_int) {
    Success = 0,
    BufferNotFound = 1,
    BufferLocked = 2,
    QueueFull = 3,
    QueueEmpty = 4,
    TooManyArgs = 5,
    PayloadOverflow = 6,
    TypeMismatch = 7,
    Unknown = -1,
};

fn toCError(err: anyerror) c_int {
    return switch (err) {
        api.RequestManagerError.BufferNotFound => @intFromEnum(CError.BufferNotFound),
        api.RequestManagerError.BufferLocked => @intFromEnum(CError.BufferLocked),
        api.RequestManagerError.QueueFull => @intFromEnum(CError.QueueFull),
        api.RequestManagerError.QueueEmpty => @intFromEnum(CError.QueueEmpty),
        api.RequestManagerError.TooManyArguments => @intFromEnum(CError.TooManyArgs),
        api.RequestManagerError.PayloadOverflow => @intFromEnum(CError.PayloadOverflow),
        api.RequestManagerError.TypeMismatch => @intFromEnum(CError.TypeMismatch),
        else => @intFromEnum(CError.Unknown),
    };
}

pub const HandleType = enum(u8) { writer, reader };

pub const RequestHandle = struct {
    handle_type: HandleType,
    writer: api.RequestWriter = undefined,
    reader: api.RequestReader = undefined,
};

threadlocal var tl_writer_handle: RequestHandle = undefined;
threadlocal var tl_reader_handle: RequestHandle = undefined;

// ==========================================
// Initialization & Deinitialization
// ==========================================

export fn request_manager_init(num_buffers: usize, max_slots_per_buffer: usize) ?*api.RequestManager {
    const allocator = std.heap.c_allocator;
    const buffers = allocator.alloc(types.RequestBuffer, num_buffers) catch return null;
    @memset(std.mem.sliceAsBytes(buffers), 0);

    const bytes_per_buffer = 2 * max_slots_per_buffer * @sizeOf(types.Request);
    const raw_memory = allocator.alloc(u8, num_buffers * bytes_per_buffer) catch {
        allocator.free(buffers);
        return null;
    };
    @memset(raw_memory, 0);

    for (buffers, 0..) |*buf, i| {
        buf.* = types.RequestBuffer{
            .name = 0,
            .namespace = 0,
            .ptr_base = @intCast(i * bytes_per_buffer),
            .max_slots = @intCast(max_slots_per_buffer),
        };
    }

    const manager = allocator.create(api.RequestManager) catch {
        allocator.free(raw_memory);
        allocator.free(buffers);
        return null;
    };

    manager.* = api.RequestManager.init(buffers, raw_memory);
    return manager;
}

export fn request_manager_deinit(manager: ?*api.RequestManager) void {
    const self = manager orelse return;
    const allocator = std.heap.c_allocator;
    allocator.free(self.raw_memory);
    allocator.free(self.buffers);
    allocator.destroy(self);
}

// ==========================================
// PRODUCER API
// ==========================================

export fn request_push_begin(manager: ?*api.RequestManager, name: u64, ns: u64, cmd: u64) ?*RequestHandle {
    const self = manager orelse return null;
    const writer = self.pushRequest(name, ns, cmd) catch return null;
    tl_writer_handle = RequestHandle{
        .handle_type = .writer,
        .writer = writer,
    };
    return &tl_writer_handle;
}

export fn request_push_int64(handle: ?*RequestHandle, val: i64) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .writer) return @intFromEnum(CError.Unknown);
    h.writer.pushInt64(val) catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_push_uint64(handle: ?*RequestHandle, val: u64) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .writer) return @intFromEnum(CError.Unknown);
    h.writer.pushUint64(val) catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_push_float(handle: ?*RequestHandle, val: f64) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .writer) return @intFromEnum(CError.Unknown);
    h.writer.pushFloat(val) catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_push_string(handle: ?*RequestHandle, str: [*c]const u8, len: usize) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .writer) return @intFromEnum(CError.Unknown);
    if (str == null and len > 0) return @intFromEnum(CError.Unknown);
    const slice = if (len > 0) str[0..len] else "";
    h.writer.pushString(slice) catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_push_bytes(handle: ?*RequestHandle, data: [*c]const u8, len: usize) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .writer) return @intFromEnum(CError.Unknown);
    if (data == null and len > 0) return @intFromEnum(CError.Unknown);
    const slice = if (len > 0) data[0..len] else "";
    h.writer.pushBytes(slice) catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_push_commit(handle: ?*RequestHandle) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .writer) return @intFromEnum(CError.Unknown);
    h.writer.commit();
    return @intFromEnum(CError.Success);
}

// ==========================================
// CONSUMER API
// ==========================================

export fn request_lock(manager: ?*api.RequestManager, name: u64, ns: u64, owner: u64) c_int {
    const self = manager orelse return @intFromEnum(CError.Unknown);
    self.lockBuffer(name, ns, owner) catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_unlock(manager: ?*api.RequestManager, name: u64, ns: u64, owner: u64) void {
    const self = manager orelse return;
    self.unlockBuffer(name, ns, owner);
}

export fn request_count(manager: ?*api.RequestManager, name: u64, ns: u64, owner: u64) u32 {
    const self = manager orelse return 0;
    return self.getRequestCount(name, ns, owner) catch 0;
}

export fn request_pop_begin(manager: ?*api.RequestManager, name: u64, ns: u64, owner: u64) ?*RequestHandle {
    const self = manager orelse return null;
    const reader = self.popRequest(name, ns, owner) catch return null;
    tl_reader_handle = RequestHandle{
        .handle_type = .reader,
        .reader = reader,
    };
    return &tl_reader_handle;
}

export fn request_get_command(handle: ?*RequestHandle) u64 {
    const h = handle orelse return 0;
    if (h.handle_type != .reader) return 0;
    return h.reader.getCommand();
}

export fn request_pop_int64(handle: ?*RequestHandle, out_val: *i64) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .reader) return @intFromEnum(CError.Unknown);
    out_val.* = h.reader.popInt64() catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_pop_uint64(handle: ?*RequestHandle, out_val: *u64) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .reader) return @intFromEnum(CError.Unknown);
    out_val.* = h.reader.popUint64() catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_pop_float(handle: ?*RequestHandle, out_val: *f64) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .reader) return @intFromEnum(CError.Unknown);
    out_val.* = h.reader.popFloat() catch |err| return toCError(err);
    return @intFromEnum(CError.Success);
}

export fn request_pop_string(handle: ?*RequestHandle, out_ptr: [*c][*c]const u8, out_len: *usize) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .reader) return @intFromEnum(CError.Unknown);
    const slice = h.reader.popString() catch |err| return toCError(err);
    out_ptr.* = slice.ptr;
    out_len.* = slice.len;
    return @intFromEnum(CError.Success);
}

export fn request_pop_bytes(handle: ?*RequestHandle, out_ptr: [*c][*c]const u8, out_len: *usize) c_int {
    const h = handle orelse return @intFromEnum(CError.Unknown);
    if (h.handle_type != .reader) return @intFromEnum(CError.Unknown);
    const slice = h.reader.popBytes() catch |err| return toCError(err);
    out_ptr.* = slice.ptr;
    out_len.* = slice.len;
    return @intFromEnum(CError.Success);
}
