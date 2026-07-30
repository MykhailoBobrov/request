const std = @import("std");

/// Maximum number of arguments allowed in a single request.
pub const MAX_ARG: usize = 5;
/// Default maximum request slots per sub-buffer.
pub const MAX_BUFFER_SLOTS: usize = 30;

/// Type tags for request arguments, mirroring supported data types.
pub const ArgType = enum(u8) {
    Int64,
    Uint64,
    Float,
    String,
    Bytes,
};

/// Header managing a double-buffered queue of incoming requests.
pub const RequestBuffer = struct {
    /// Unique identifier for the variable or context.
    name: u64 = 0,
    /// Namespace scoping the request.
    namespace: u64 = 0,
    /// Identifier of the entity that owns this request buffer.
    owner: u64 = 0,

    /// Byte offset of this buffer's region in raw_memory.
    /// Total region size = 2 * max_slots * @sizeOf(Request).
    ptr_base: u32 = 0,
    /// Number of Request slots in ONE sub-buffer.
    max_slots: u32 = 0,

    /// Active back-buffer index (0 or 1). Producers write to back-buffer.
    active_back: u1 = 0,
    /// Number of requests written to current back-buffer.
    back_count: u32 = 0,

    /// Number of requests available in front-buffer (after swap).
    front_count: u32 = 0,
    /// Next request index to pop from front-buffer.
    front_head: u32 = 0,

    /// Exclusive lock status for consumer reading.
    is_locked: bool = false,
};

/// Structure representing a single command request with embedded arguments and payload.
pub const Request = struct {
    /// Command opcode or identifier to execute.
    command: u64 = 0,
    /// Total payload bytes used in this request.
    current_request_size: u32 = 0,
    /// Type descriptors for up to `MAX_ARG` arguments.
    arg_types: [MAX_ARG]ArgType = [_]ArgType{.Int64} ** MAX_ARG,
    /// Raw payload buffer containing argument values and extra data.
    payload: [64]u8 = [_]u8{0} ** 64,
};

