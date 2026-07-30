const std = @import("std");
const types = @import("types.zig");

pub const RequestManagerError = error{
    BufferNotFound,
    BufferLocked,
    QueueFull,
    QueueEmpty,
    TooManyArguments,
    PayloadOverflow,
    TypeMismatch,
};

/// Manages pools of request queues with zero allocations. Memory is passed from outside.
pub const RequestManager = struct {
    /// Array of buffer headers (queues).
    buffers: []types.RequestBuffer,
    /// Continuous raw memory array where `Request` structures physically reside.
    raw_memory: []u8,

    /// Embedded writer cursor for C ABI handle compatibility (zero-allocation).
    active_writer: RequestWriter = undefined,
    /// Embedded reader cursor for C ABI handle compatibility (zero-allocation).
    active_reader: RequestReader = undefined,

    const Self = @This();

    pub fn init(buffers: []types.RequestBuffer, raw_memory: []u8) Self {
        return Self{
            .buffers = buffers,
            .raw_memory = raw_memory,
        };
    }

    pub fn findBuffer(self: *Self, name: u64, namespace: u64) ?*types.RequestBuffer {
        for (self.buffers) |*buf| {
            if (buf.name == name and buf.namespace == namespace) {
                return buf;
            }
        }
        for (self.buffers) |*buf| {
            if (buf.name == 0 and buf.namespace == 0) {
                buf.name = name;
                buf.namespace = namespace;
                return buf;
            }
        }
        return null;
    }


    // --- PRODUCER API ---

    /// Creates a new request in the specified buffer and returns a writer cursor.
    pub fn pushRequest(self: *Self, name: u64, namespace: u64, command: u64) RequestManagerError!RequestWriter {
        const buf = self.findBuffer(name, namespace) orelse return error.BufferNotFound;

        if (buf.back_count >= buf.max_slots) {
            return error.QueueFull;
        }

        const sub_index: usize = buf.active_back;
        const slot_index: usize = buf.back_count;
        const total_slot_index = sub_index * buf.max_slots + slot_index;
        const byte_offset = buf.ptr_base + @as(u32, @intCast(total_slot_index * @sizeOf(types.Request)));

        if (byte_offset + @sizeOf(types.Request) > self.raw_memory.len) {
            return error.PayloadOverflow;
        }

        const req_ptr: *types.Request = @ptrCast(@alignCast(&self.raw_memory[byte_offset]));
        req_ptr.* = types.Request{
            .command = command,
            .current_request_size = 0,
        };

        return RequestWriter{
            .req = req_ptr,
            .buffer = buf,
            .arg_index = 0,
            .payload_offset = 0,
        };
    }

    // --- CONSUMER API ---

    /// Locks the buffer for exclusive reading and performs double-buffer SWAP.
    pub fn lockBuffer(self: *Self, name: u64, namespace: u64, owner: u64) RequestManagerError!void {
        const buf = self.findBuffer(name, namespace) orelse return error.BufferNotFound;

        if (buf.is_locked) {
            return error.BufferLocked;
        }

        buf.owner = owner;
        buf.is_locked = true;

        // Perform double-buffering swap:
        // Current back-buffer becomes the new front-buffer.
        buf.active_back ^= 1;
        buf.front_count = buf.back_count;
        buf.back_count = 0;
        buf.front_head = 0;
    }

    /// Unlocks the buffer after processing.
    pub fn unlockBuffer(self: *Self, name: u64, namespace: u64, owner: u64) void {
        const buf = self.findBuffer(name, namespace) orelse return;
        if (buf.owner == owner or buf.owner == 0) {
            buf.is_locked = false;
        }
    }

    /// Returns the number of pending requests in the front-buffer.
    pub fn getRequestCount(self: *Self, name: u64, namespace: u64, owner: u64) RequestManagerError!u32 {
        const buf = self.findBuffer(name, namespace) orelse return error.BufferNotFound;
        if (!buf.is_locked or (buf.owner != 0 and buf.owner != owner)) {
            return error.BufferLocked;
        }
        return buf.front_count;
    }

    /// Pops the next request from the front-buffer and returns a reader cursor.
    pub fn popRequest(self: *Self, name: u64, namespace: u64, owner: u64) RequestManagerError!RequestReader {
        const buf = self.findBuffer(name, namespace) orelse return error.BufferNotFound;
        if (!buf.is_locked or (buf.owner != 0 and buf.owner != owner)) {
            return error.BufferLocked;
        }

        if (buf.front_head >= buf.front_count) {
            return error.QueueEmpty;
        }

        const front_sub_index: usize = buf.active_back ^ 1;
        const slot_index: usize = buf.front_head;
        const total_slot_index = front_sub_index * buf.max_slots + slot_index;
        const byte_offset = buf.ptr_base + @as(u32, @intCast(total_slot_index * @sizeOf(types.Request)));

        if (byte_offset + @sizeOf(types.Request) > self.raw_memory.len) {
            return error.PayloadOverflow;
        }

        const req_ptr: *const types.Request = @ptrCast(@alignCast(&self.raw_memory[byte_offset]));
        buf.front_head += 1;

        return RequestReader{
            .req = req_ptr,
            .arg_index = 0,
            .payload_offset = 0,
        };
    }
};

/// Writer cursor for safe operand serialization into request payload.
pub const RequestWriter = struct {
    req: *types.Request,
    buffer: *types.RequestBuffer,
    arg_index: usize = 0,
    payload_offset: usize = 0,

    pub fn pushInt64(self: *RequestWriter, val: i64) RequestManagerError!void {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.payload_offset + @sizeOf(i64) > self.req.payload.len) return error.PayloadOverflow;

        const bytes = std.mem.asBytes(&val);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 8], bytes);
        self.req.arg_types[self.arg_index] = .Int64;
        self.arg_index += 1;
        self.payload_offset += 8;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));
    }

    pub fn pushUint64(self: *RequestWriter, val: u64) RequestManagerError!void {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.payload_offset + @sizeOf(u64) > self.req.payload.len) return error.PayloadOverflow;

        const bytes = std.mem.asBytes(&val);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 8], bytes);
        self.req.arg_types[self.arg_index] = .Uint64;
        self.arg_index += 1;
        self.payload_offset += 8;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));
    }

    pub fn pushFloat(self: *RequestWriter, val: f64) RequestManagerError!void {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.payload_offset + @sizeOf(f64) > self.req.payload.len) return error.PayloadOverflow;

        const bytes = std.mem.asBytes(&val);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 8], bytes);
        self.req.arg_types[self.arg_index] = .Float;
        self.arg_index += 1;
        self.payload_offset += 8;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));
    }

    pub fn pushString(self: *RequestWriter, str: []const u8) RequestManagerError!void {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        const len = str.len;
        if (self.payload_offset + 4 + len > self.req.payload.len) return error.PayloadOverflow;

        const len_u32: u32 = @intCast(len);
        const len_bytes = std.mem.asBytes(&len_u32);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 4], len_bytes);
        self.payload_offset += 4;

        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + len], str);
        self.payload_offset += len;

        self.req.arg_types[self.arg_index] = .String;
        self.arg_index += 1;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));
    }

    pub fn pushStringPtr(self: *RequestWriter, length: usize) RequestManagerError![]u8 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.payload_offset + 4 + length > self.req.payload.len) return error.PayloadOverflow;

        const len_u32: u32 = @intCast(length);
        const len_bytes = std.mem.asBytes(&len_u32);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 4], len_bytes);
        self.payload_offset += 4;

        const slice = self.req.payload[self.payload_offset..self.payload_offset + length];
        self.payload_offset += length;

        self.req.arg_types[self.arg_index] = .String;
        self.arg_index += 1;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));

        return slice;
    }

    pub fn pushBytes(self: *RequestWriter, bytes: []const u8) RequestManagerError!void {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        const len = bytes.len;
        if (self.payload_offset + 4 + len > self.req.payload.len) return error.PayloadOverflow;

        const len_u32: u32 = @intCast(len);
        const len_bytes = std.mem.asBytes(&len_u32);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 4], len_bytes);
        self.payload_offset += 4;

        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + len], bytes);
        self.payload_offset += len;

        self.req.arg_types[self.arg_index] = .Bytes;
        self.arg_index += 1;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));
    }

    pub fn pushBytesPtr(self: *RequestWriter, length: usize) RequestManagerError![]u8 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.payload_offset + 4 + length > self.req.payload.len) return error.PayloadOverflow;

        const len_u32: u32 = @intCast(length);
        const len_bytes = std.mem.asBytes(&len_u32);
        @memcpy(self.req.payload[self.payload_offset..self.payload_offset + 4], len_bytes);
        self.payload_offset += 4;

        const slice = self.req.payload[self.payload_offset..self.payload_offset + length];
        self.payload_offset += length;

        self.req.arg_types[self.arg_index] = .Bytes;
        self.arg_index += 1;
        self.req.current_request_size = @as(u32, @intCast(self.payload_offset));

        return slice;
    }

    pub fn commit(self: *RequestWriter) void {
        self.buffer.back_count += 1;
    }
};

/// Reader cursor for safe operand deserialization with type validation.
pub const RequestReader = struct {
    req: *const types.Request,
    arg_index: usize = 0,
    payload_offset: usize = 0,

    pub fn getCommand(self: *const RequestReader) u64 {
        return self.req.command;
    }

    pub fn popInt64(self: *RequestReader) RequestManagerError!i64 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.req.arg_types[self.arg_index] != .Int64) return error.TypeMismatch;
        if (self.payload_offset + @sizeOf(i64) > self.req.payload.len) return error.PayloadOverflow;

        const val = std.mem.bytesToValue(i64, self.req.payload[self.payload_offset..self.payload_offset + 8]);
        self.arg_index += 1;
        self.payload_offset += 8;
        return val;
    }

    pub fn popUint64(self: *RequestReader) RequestManagerError!u64 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.req.arg_types[self.arg_index] != .Uint64) return error.TypeMismatch;
        if (self.payload_offset + @sizeOf(u64) > self.req.payload.len) return error.PayloadOverflow;

        const val = std.mem.bytesToValue(u64, self.req.payload[self.payload_offset..self.payload_offset + 8]);
        self.arg_index += 1;
        self.payload_offset += 8;
        return val;
    }

    pub fn popFloat(self: *RequestReader) RequestManagerError!f64 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.req.arg_types[self.arg_index] != .Float) return error.TypeMismatch;
        if (self.payload_offset + @sizeOf(f64) > self.req.payload.len) return error.PayloadOverflow;

        const val = std.mem.bytesToValue(f64, self.req.payload[self.payload_offset..self.payload_offset + 8]);
        self.arg_index += 1;
        self.payload_offset += 8;
        return val;
    }

    pub fn popString(self: *RequestReader) RequestManagerError![]const u8 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.req.arg_types[self.arg_index] != .String) return error.TypeMismatch;
        if (self.payload_offset + 4 > self.req.payload.len) return error.PayloadOverflow;

        const len = std.mem.bytesToValue(u32, self.req.payload[self.payload_offset..self.payload_offset + 4]);
        self.payload_offset += 4;

        if (self.payload_offset + len > self.req.payload.len) return error.PayloadOverflow;

        const slice = self.req.payload[self.payload_offset..self.payload_offset + len];
        self.payload_offset += len;
        self.arg_index += 1;
        return slice;
    }

    pub fn popBytes(self: *RequestReader) RequestManagerError![]const u8 {
        if (self.arg_index >= types.MAX_ARG) return error.TooManyArguments;
        if (self.req.arg_types[self.arg_index] != .Bytes) return error.TypeMismatch;
        if (self.payload_offset + 4 > self.req.payload.len) return error.PayloadOverflow;

        const len = std.mem.bytesToValue(u32, self.req.payload[self.payload_offset..self.payload_offset + 4]);
        self.payload_offset += 4;

        if (self.payload_offset + len > self.req.payload.len) return error.PayloadOverflow;

        const slice = self.req.payload[self.payload_offset..self.payload_offset + len];
        self.payload_offset += len;
        self.arg_index += 1;
        return slice;
    }
};
