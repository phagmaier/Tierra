const std = @import("std");
const builtin = @import("builtin");

const DEFAULTSIZE: usize = 50000;
const DEFAULTSTACKSIZE: usize = 10;
const MAX_TEMPLATE_LEN: usize = 10;
const DEFAULTITERATIONS: usize = 5000000;
const REAPER_THRESHOLD: usize = 80;

pub const Instruction = enum(usize) {
    nop0,
    nop1,
    incax,
    incbx,
    decax,
    decbx,
    push1,
    push2,
    pop1,
    pop2,
    swap,
    jmp,
    call1,
    call2,
    ret1,
    ret2,
    mal,
    mov,
    div,
    adr,
    subab,
    zero,
    ifz,
    inccx,
    deccx,
    movac,
};

pub const Soup = struct {
    max: usize,
    arr: []usize,
    occupied: []bool,
    occupiedCount: usize,

    pub fn init(allocator: std.mem.Allocator, max: usize) !Soup {
        const arr = try allocator.alloc(usize, max);
        const occupied = try allocator.alloc(bool, max);
        @memset(arr, 0);
        @memset(occupied, false);
        return .{ .max = max, .arr = arr, .occupied = occupied, .occupiedCount = 0 };
    }

    pub fn deinit(self: *Soup, allocator: std.mem.Allocator) void {
        allocator.free(self.arr);
        allocator.free(self.occupied);
    }

    pub fn wrap(self: *Soup, index: usize) usize {
        return @mod(index, self.max);
    }

    pub fn occupancy(self: *Soup) usize {
        return (self.occupiedCount * 100) / self.max;
    }

    pub fn mal(self: *Soup, size: usize, parentStart: usize, parentSize: usize) ?usize {
        if (size == 0 or size >= self.max) return null;
        for (0..self.max) |i| {
            const start = self.wrap(parentStart + parentSize + i);
            var found = true;
            for (0..size) |j| {
                const idx = self.wrap(start + j);
                if (self.occupied[idx]) {
                    found = false;
                    break;
                }
            }
            if (found) {
                for (0..size) |k| {
                    const idx = self.wrap(start + k);
                    self.occupied[idx] = true;
                }
                self.occupiedCount += size;
                return start;
            }
        }
        return null;
    }

    pub fn free(self: *Soup, start: usize, size: usize) void {
        for (0..size) |i| {
            const idx = self.wrap(start + i);
            if (self.occupied[idx]) {
                self.occupied[idx] = false;
                self.occupiedCount -|= 1;
            }
        }
    }
};

pub const Stack = struct {
    arr: []usize,
    top: usize,
    max: usize,

    pub fn init(allocator: std.mem.Allocator, stackSize: usize) !Stack {
        const arr = try allocator.alloc(usize, stackSize);
        @memset(arr, 0);
        return .{ .arr = arr, .top = 0, .max = stackSize };
    }

    pub fn deinit(self: *Stack, allocator: std.mem.Allocator) void {
        allocator.free(self.arr);
    }

    pub fn push(self: *Stack, value: usize) bool {
        if (self.top >= self.max) return false;
        self.arr[self.top] = value;
        self.top += 1;
        return true;
    }

    pub fn pop(self: *Stack) ?usize {
        if (self.top == 0) return null;
        self.top -= 1;
        return self.arr[self.top];
    }
};

pub const Cpu = struct {
    const NUMINSTRUCTIONS = @typeInfo(Instruction).@"enum".fields.len;
    const MUTATIONODDS: usize = 1000;
    rand: std.Random,
    ip: usize,
    ax: usize,
    bx: usize,
    cx: usize,
    stack1: Stack,
    stack2: Stack,
    start: usize,
    length: usize,
    errors: usize,
    childStart: usize,
    childLength: usize,
    birth: usize,

    pub fn init(stackSize: usize, allocator: std.mem.Allocator, start: usize, rand: std.Random, length: usize, birth: usize) !Cpu {
        return .{
            .rand = rand,
            .ip = start,
            .ax = 0,
            .bx = 0,
            .cx = 0,
            .stack1 = try Stack.init(allocator, stackSize),
            .stack2 = try Stack.init(allocator, stackSize),
            .start = start,
            .length = length,
            .errors = 0,
            .childStart = 0,
            .childLength = 0,
            .birth = birth,
        };
    }

    pub fn deinit(self: *Cpu, allocator: std.mem.Allocator) void {
        self.stack1.deinit(allocator);
        self.stack2.deinit(allocator);
    }

    pub fn swapRegs(self: *Cpu) void {
        const tmp = self.ax;
        self.ax = self.bx;
        self.bx = tmp;
    }

    pub fn templateSearch(self: *Cpu, soup: *Soup) ?usize {
        var complement: [MAX_TEMPLATE_LEN]usize = undefined;
        var template_len: usize = 0;
        var scan = self.ip;

        while (template_len < MAX_TEMPLATE_LEN) {
            const inst = soup.arr[scan];
            if (inst != @intFromEnum(Instruction.nop0) and inst != @intFromEnum(Instruction.nop1)) break;
            complement[template_len] = if (inst == @intFromEnum(Instruction.nop0))
                @intFromEnum(Instruction.nop1)
            else
                @intFromEnum(Instruction.nop0);
            template_len += 1;
            scan = soup.wrap(scan + 1);
        }

        if (template_len == 0) return null;

        self.ip = scan;

        var search_pos = scan;
        var searched: usize = 0;

        while (searched < soup.max) {
            var matched: usize = 0;
            while (matched < template_len) {
                if (soup.arr[soup.wrap(search_pos + matched)] != complement[matched]) break;
                matched += 1;
            }
            if (matched == template_len) {
                return soup.wrap(search_pos + template_len);
            }
            search_pos = soup.wrap(search_pos + 1);
            searched += 1;
        }

        return null;
    }

    pub fn adrSearch(self: *Cpu, soup: *Soup) ?usize {
        var complement: [MAX_TEMPLATE_LEN]usize = undefined;
        var template_len: usize = 0;
        var scan = self.ip;

        while (template_len < MAX_TEMPLATE_LEN) {
            const inst = soup.arr[scan];
            if (inst != @intFromEnum(Instruction.nop0) and inst != @intFromEnum(Instruction.nop1)) break;
            complement[template_len] = if (inst == @intFromEnum(Instruction.nop0))
                @intFromEnum(Instruction.nop1)
            else
                @intFromEnum(Instruction.nop0);
            template_len += 1;
            scan = soup.wrap(scan + 1);
        }

        if (template_len == 0) return null;

        self.ip = scan;

        var search_pos = scan;
        var searched: usize = 0;

        while (searched < soup.max) {
            var matched: usize = 0;
            while (matched < template_len) {
                if (soup.arr[soup.wrap(search_pos + matched)] != complement[matched]) break;
                matched += 1;
            }
            if (matched == template_len) {
                return search_pos;
            }
            search_pos = soup.wrap(search_pos + 1);
            searched += 1;
        }

        return null;
    }

    fn mutate(self: *Cpu) bool {
        return self.rand.intRangeAtMost(usize, 1, Cpu.MUTATIONODDS) == 1;
    }

    pub fn execute(self: *Cpu, soup: *Soup) bool {
        self.ip = soup.wrap(self.ip);
        const raw = soup.arr[self.ip];
        self.ip = soup.wrap(self.ip + 1);

        if (raw >= Cpu.NUMINSTRUCTIONS) {
            self.errors += 1;
            return false;
        }

        const opcode: Instruction = @enumFromInt(raw);
        switch (opcode) {
            .nop0, .nop1 => {},
            .incax => self.ax +%= 1,
            .incbx => self.bx +%= 1,
            .decax => self.ax -%= 1,
            .decbx => self.bx -%= 1,
            .push1 => {
                if (!self.stack1.push(self.ax)) self.errors += 1;
            },
            .push2 => {
                if (!self.stack2.push(self.ax)) self.errors += 1;
            },
            .pop1 => {
                self.ax = self.stack1.pop() orelse {
                    self.errors += 1;
                    return false;
                };
            },
            .pop2 => {
                self.ax = self.stack2.pop() orelse {
                    self.errors += 1;
                    return false;
                };
            },
            .swap => self.swapRegs(),
            .jmp => {
                if (self.templateSearch(soup)) |addr| {
                    self.ip = addr;
                } else self.errors += 1;
            },
            .call1 => {
                if (self.templateSearch(soup)) |addr| {
                    if (!self.stack1.push(self.ip)) self.errors += 1;
                    self.ip = addr;
                } else self.errors += 1;
            },
            .call2 => {
                if (self.templateSearch(soup)) |addr| {
                    if (!self.stack2.push(self.ip)) self.errors += 1;
                    self.ip = addr;
                } else self.errors += 1;
            },
            .ret1 => {
                self.ip = self.stack1.pop() orelse {
                    self.errors += 1;
                    return false;
                };
            },
            .ret2 => {
                self.ip = self.stack2.pop() orelse {
                    self.errors += 1;
                    return false;
                };
            },
            .mal => {
                if (self.childLength > 0) {
                    soup.free(self.childStart, self.childLength);
                    self.childStart = 0;
                    self.childLength = 0;
                }
                const start = soup.mal(self.ax, self.start, self.length);
                if (start) |s| {
                    self.childStart = s;
                    self.childLength = self.ax;
                    self.ax = s;
                } else {
                    self.errors += 1;
                    self.childStart = 0;
                    self.childLength = 0;
                }
            },
            .mov => {
                const dest = soup.wrap(self.bx);
                const offset = soup.wrap(dest -% self.childStart);
                if (self.childLength > 0 and offset < self.childLength) {
                    if (self.mutate()) {
                        soup.arr[dest] = self.rand.intRangeAtMost(usize, 0, Cpu.NUMINSTRUCTIONS - 1);
                    } else {
                        soup.arr[dest] = soup.arr[soup.wrap(self.ax)];
                    }
                } else {
                    self.errors += 1;
                }
            },
            .div => {
                if (self.childLength > 0) {
                    return true;
                }
                self.errors += 1;
            },
            .adr => {
                if (self.adrSearch(soup)) |addr| {
                    self.ax = addr;
                } else self.errors += 1;
            },
            .subab => {
                self.ax = self.ax -% self.bx;
            },
            .zero => {
                self.cx = 0;
            },
            .ifz => {
                if (self.cx == 0) {
                    self.ip = soup.wrap(self.ip + 1);
                }
            },
            .inccx => self.cx +%= 1,
            .deccx => self.cx -%= 1,
            .movac => {
                self.cx = self.ax;
            },
        }
        return false;
    }
};

pub const LocCpu = struct {
    start: usize,
    size: usize,
    pub fn init(start: usize, size: usize) LocCpu {
        return .{ .start = start, .size = size };
    }
};

pub const Scheduler = struct {
    const COSMICRAYINTERVAL: usize = 10000;
    allocator: std.mem.Allocator,
    rand: std.Random,
    stackSize: usize,
    cpus: std.ArrayList(Cpu),
    newcpus: std.ArrayList(LocCpu),
    soup: Soup,
    iterations: usize,
    totalSteps: usize,

    pub fn init(allocator: std.mem.Allocator, soupSize: usize, stackSize: usize, rand: std.Random, iterations: usize) !Scheduler {
        var self: Scheduler = .{
            .allocator = allocator,
            .rand = rand,
            .stackSize = stackSize,
            .cpus = std.ArrayList(Cpu).empty,
            .newcpus = std.ArrayList(LocCpu).empty,
            .soup = try Soup.init(allocator, soupSize),
            .iterations = iterations,
            .totalSteps = 0,
        };
        try self.injectAncestor();
        return self;
    }

    pub fn deinit(self: *Scheduler) void {
        for (self.cpus.items) |*cpu| {
            cpu.deinit(self.allocator);
        }
        self.cpus.deinit(self.allocator);
        self.newcpus.deinit(self.allocator);
        self.soup.deinit(self.allocator);
    }

    fn injectAncestor(self: *Scheduler) !void {
        const ancestor = [_]Instruction{
            .nop1,  .nop1,  .nop1,  .nop1,

            .adr,   .nop0,  .nop0,  .nop0,
            .nop0,  .push1, .adr,   .nop0,
            .nop1,  .nop0,  .nop1,  .incax,
            .incax, .incax, .incax, .swap,
            .pop1,  .push1, .swap,  .subab,

            .movac, .mal,   .swap,  .pop1,

            .nop0,  .nop0,  .nop1,  .mov,
            .incax, .incbx, .deccx, .ifz,
            .jmp,   .nop1,  .nop1,  .nop0,

            .div,   .jmp,   .nop0,  .nop0,
            .nop0,  .nop0,  .nop1,  .nop0,
            .nop1,  .nop0,
        };

        for (ancestor, 0..) |inst, i| {
            self.soup.arr[i] = @intFromEnum(inst);
            self.soup.occupied[i] = true;
        }
        self.soup.occupiedCount = ancestor.len;

        const cpu = try Cpu.init(self.stackSize, self.allocator, 0, self.rand, ancestor.len, 0);
        try self.cpus.append(self.allocator, cpu);
    }

    fn reap(self: *Scheduler) void {
        if (self.cpus.items.len <= 1) return;

        var worst: usize = 0;
        var worstScore: usize = 0;

        for (self.cpus.items, 0..) |cpu, i| {
            const age = self.totalSteps -| cpu.birth;
            const score = cpu.errors *| 1000 +| age;
            if (score > worstScore) {
                worstScore = score;
                worst = i;
            }
        }

        const start = self.cpus.items[worst].start;
        const length = self.cpus.items[worst].length;
        const childStart = self.cpus.items[worst].childStart;
        const childLength = self.cpus.items[worst].childLength;

        self.cpus.items[worst].deinit(self.allocator);

        self.soup.free(start, length);
        if (childLength > 0) {
            self.soup.free(childStart, childLength);
        }

        self.cpus.items[worst] = self.cpus.items[self.cpus.items.len - 1];
        _ = self.cpus.pop();
    }

    fn cosmicRay(self: *Scheduler) void {
        const idx = self.rand.intRangeAtMost(usize, 0, self.soup.max - 1);
        const inst = self.rand.intRangeAtMost(usize, 0, Cpu.NUMINSTRUCTIONS - 1);
        self.soup.arr[idx] = inst;
    }

    pub fn run(self: *Scheduler) !void {
        var cosmicCounter: usize = 0;
        var lastReport: usize = 0;

        for (0..self.iterations) |_| {
            var i: usize = 0;
            while (i < self.cpus.items.len) : (i += 1) {
                const shouldDiv = self.cpus.items[i].execute(&self.soup);
                self.totalSteps += 1;
                cosmicCounter += 1;

                if (cosmicCounter >= Scheduler.COSMICRAYINTERVAL) {
                    self.cosmicRay();
                    cosmicCounter = 0;
                }

                if (shouldDiv) {
                    const cpu = &self.cpus.items[i];
                    const loc = LocCpu.init(cpu.childStart, cpu.childLength);
                    cpu.childStart = 0;
                    cpu.childLength = 0;
                    try self.newcpus.append(self.allocator, loc);
                }
            }

            for (self.newcpus.items) |loc| {
                const newCpu = try Cpu.init(
                    self.stackSize,
                    self.allocator,
                    loc.start,
                    self.rand,
                    loc.size,
                    self.totalSteps,
                );
                try self.cpus.append(self.allocator, newCpu);
            }
            self.newcpus.clearRetainingCapacity();

            while (self.soup.occupancy() > REAPER_THRESHOLD and self.cpus.items.len > 1) {
                self.reap();
            }

            if (self.totalSteps -| lastReport >= 100000) {
                std.debug.print("steps: {d}  organisms: {d}  occupancy: {d}%\n", .{
                    self.totalSteps,
                    self.cpus.items.len,
                    self.soup.occupancy(),
                });
                lastReport = self.totalSteps;
            }
        }
    }
};

pub fn main() !void {
    var da = std.heap.DebugAllocator(.{}){};
    const allocator = if (builtin.mode == .Debug)
        da.allocator()
    else
        std.heap.smp_allocator;
    defer _ = da.deinit();

    var prng: std.Random.DefaultPrng = .init(blk: {
        var seed: u64 = undefined;
        try std.posix.getrandom(std.mem.asBytes(&seed));
        break :blk seed;
    });
    const rand = prng.random();

    var scheduler = try Scheduler.init(allocator, DEFAULTSIZE, DEFAULTSTACKSIZE, rand, DEFAULTITERATIONS);
    defer scheduler.deinit();

    std.debug.print("Tierra starting: soup={d} ancestor={d} instructions\n", .{
        DEFAULTSIZE,
        scheduler.cpus.items[0].length,
    });

    try scheduler.run();

    std.debug.print("Tierra finished: {d} organisms alive, {d}% occupancy\n", .{
        scheduler.cpus.items.len,
        scheduler.soup.occupancy(),
    });
}
