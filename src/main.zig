const std = @import("std");
const builtin = @import("builtin");
pub fn main() !void {
    var da = std.heap.DebugAllocator(.{}){};
    const allocator = if (builtin.mode == .Debug)
        da.allocator()
    else
        std.heap.smp_allocator;
    _ = allocator;

    defer _ = da.deinit();
}
