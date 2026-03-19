const std = @import("std");
const builtin = @import("builtin");

const DEFAULTSIZE: usize = 50000;
const DEFAULTSTACKSIZE: usize = 10;
const MAX_TEMPLATE_LEN: usize = 10;
const DEFAULTITERATIONS: usize = 1000000;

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
};

pub const Soup = struct {
    max: usize,
    arr: []usize,
    occupied: []bool,

    pub fn init(allocator: std.mem.Allocator, max: usize) !Soup {
        const arr = try allocator.alloc(usize, max);
        const occupied = try allocator.alloc(bool, max);
        @memset(arr, 0);
        @memset(occupied, false);
        return .{ .max = max, .arr = arr, .occupied = occupied };
    }

    pub fn deinit(self: *Soup, allocator: std.mem.Allocator) void {
        allocator.free(self.arr);
        allocator.free(self.occupied);
    }

    pub fn wrap(self: *Soup, index: usize) usize {
        return @mod(index, self.max);
    }

    pub fn mal(self: *Soup, size: usize, parentStart: usize, parentSize: usize) ?usize {
        if (size == 0 or size >= self.max) return null;
        var start = self.wrap(parentStart + parentSize);
        var count: usize = 0;
        for (0..self.max) |i| {
            start = self.wrap(parentStart + parentSize + i);
            for (0..size) |j| {
                const idx = self.wrap(start + j);
                if (self.occupied[idx] == true) {
                    count = 0;
                    break;
                } else count += 1;
            }
            if (count == size) {
                for (0..size) |k| {
                    const idx = self.wrap(start + k);
                    self.occupied[idx] = true;
                }
                return start;
            }
        }
        return null;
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
    const MUTATIONODDS: usize = 10000;
    rand: std.Random,
    ip: usize,
    ax: usize,
    bx: usize,
    stack1: Stack,
    stack2: Stack,
    start: usize,
    length: usize,
    errors: usize,
    childStart: usize,
    childLength: usize,

    pub fn init(stackSize: usize, allocator: std.mem.Allocator, start: usize, rand: std.Random, length: usize) !Cpu {
        return .{
            .rand = rand,
            .ip = start,
            .ax = 0,
            .bx = 0,
            .stack1 = try Stack.init(allocator, stackSize),
            .stack2 = try Stack.init(allocator, stackSize),
            .start = start,
            .length = length,
            .errors = 0,
            .childStart = 0,
            .childLength = 0,
        };
    }

    pub fn deinit(self: *Cpu, allocator: std.mem.Allocator) void {
        self.stack1.deinit(allocator);
        self.stack2.deinit(allocator);
    }

    pub fn swap(self: *Cpu) void {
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

    fn mutate(self: *Cpu) bool {
        return self.rand.intRangeAtMost(usize, 1, Cpu.MUTATIONODDS) == 1;
    }

    //Will return true when you need to make a new cpu
    pub fn execute(self: *Cpu, soup: *Soup) bool {
        const raw = soup.arr[self.ip];
        self.ip = soup.wrap(self.ip + 1);

        if (raw > @intFromEnum(Instruction.ret2)) {
            self.errors += 1;
            return;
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
                };
            },
            .pop2 => {
                self.ax = self.stack2.pop() orelse {
                    self.errors += 1;
                };
            },
            .swap => self.swap(),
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
                    return;
                };
            },
            .ret2 => {
                self.ip = self.stack2.pop() orelse {
                    self.errors += 1;
                    return;
                };
            },

            //mal uses the value in ax as the size requested
            .mal => {
                const start = soup.mal(self.ax);
                if (start) |s| {
                    self.childStart = s;
                    self.childLength = self.ax;
                } else {
                    self.errors += 1;
                    self.ax = 0;
                    self.childStart = 0;
                    self.childLength = 0;
                }
            },
            //uses the value in ax
            .mov => {
                const idx = soup.wrap(self.ax);
                if (self.mutate()) soup.arr[idx] = self.rand.intRangeAtMost(usize, 0, Cpu.NUMINSTRUCTIONS - 1) else soup.arr[idx] = self.ax;
            },
            //time to make a new cpu
            .div => return true,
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
    const MUTATE: usize = 10000;
    allocator: std.mem.Allocator,
    rand: std.Random,
    stackSize: usize,
    cpus: std.ArrayList(Cpu),
    newcpus: std.ArrayList(LocCpu),
    soup: Soup,
    iterations: usize,

    pub fn init(allocator: std.mem.Allocator, soupSize: usize, stackSize: usize, rand: std.Random, iterations: usize) !Scheduler {
        var self: Scheduler = .{
            .allocator = allocator,
            .rand = rand,
            .stackSize = stackSize,
            .cpus = std.ArrayList(Cpu).empty,
            .newcpus = std.ArrayList(LocCpu).empty,
            .soup = Soup.init(allocator, soupSize),
            .iterations = iterations,
        };
        try self.makeFirstProgram();
        return self;
    }
    pub fn deinit(self: *Scheduler) void {
        for (self.cpus.items) |*cpu| {
            cpu.deinit(self.allocator);
        }
        self.cpus.deinit(self.allocator);
        self.soup.deinit(self.allocator);
    }

    //Didn't make a program but this is essentially a format write a quick piece of code to make the program
    fn makeFirstProgram(self: *Scheduler) !void {
        //const cpu = try Cpu.init(self.stackSize, self.allocator, 0, self.rand);
        //self.soup[0] = 0;
        //self.soup.occupied[0] = true;
        //try self.cpus.append(self.allocator, cpu);
        _ = self;
    }

    fn removeCpu(self: *Scheduler, idx: usize) void {
        const start = self.cpus.items[idx].start;
        const size = self.cpus.items[idx].length;
        self.cpus.items[idx].deinit(self.allocator);
        self.cpus.items[idx] = self.cpus.itemss[self.cpus.items.len - 1];
        _ = self.cpus.pop();
        for (0..size) |i| {
            self.soup.arr[self.soup.wrap(start + i)] = 0;
            self.soup.occupied[self.soup.wrap(start + i)] = false;
        }
    }

    fn mutate(self: *Scheduler) void {
        const idx = self.rand.intRangeAtMost(usize, 0, self.soup.arr.len - 1);
        const inst = self.rand.intRangeAtMost(usize, 0, Cpu.NUMINSTRUCTIONS - 1);
        self.soup[idx] = inst;
    }

    pub fn run(self: *Scheduler) !void {
        var counter: usize = 0;
        for (0..self.iterations) |_| {
            for (self.cpus.items) |*cpu| {
                const newCpu = cpu.execute(&self.soup);
                counter += 1;
                if (counter == Scheduler.MUTATE) {
                    self.mutate();
                    counter = 0;
                }
                if (newCpu) {
                    const loc = LocCpu.init(cpu.childStart, cpu.childLength);
                    try self.newcpus.append(self.allocator, loc);
                }
            }
            if (self.newcpus.items.len > 0) {
                for (self.newcpus.items) |loc| {
                    const newCpu = try Cpu.init(
                        self.stackSize,
                        self.allocator,
                        loc.start,
                        self.rand,
                        loc.size,
                    );
                    try self.cpus.append(self.allocator, newCpu);
                }
            }
        }
    }

    fn reaper() void {}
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
    var cpu = try Cpu.init(DEFAULTSTACKSIZE, allocator, 0, rand, 10);
    cpu.deinit(allocator);

    var soup = try Soup.init(allocator, DEFAULTSIZE);
    defer soup.deinit(allocator);
    const intCount = @typeInfo(Instruction).@"enum".fields.len;
    std.debug.print("The number of fields in Instruction is: {d}\n", .{intCount});
}
