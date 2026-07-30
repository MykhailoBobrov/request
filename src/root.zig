// src/root.zig — Block State Library root
// Экспортирует Zig API и C-ABI слой.
pub const api   = @import("api/api.zig");
pub const types = @import("api/types.zig");

// C-ABI export (активируется при линковке с lib)
// comptime включение: экспорт происходит при сборке в static lib
const c_export = @import("export/c.zig");
comptime {
    _ = c_export;
}
