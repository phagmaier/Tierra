# Tierra

A simplified implementation of [Tom Ray's Tierra](https://en.wikipedia.org/wiki/Tierra_(computer_simulation)) artificial life system, written in Zig.

Tierra is an artificial life simulator where self-replicating programs compete for CPU time and memory in a shared "soup." Organisms are sequences of instructions that can copy themselves, mutate via cosmic rays, and evolve over time. A reaper removes the worst-performing organisms when memory pressure is high.

## Building and Running

Requires [Zig](https://ziglang.org/) (tested with 0.15.x).

```bash
cd src
zig run main.zig
```

Or using the build system:

```bash
zig build run
```

## How It Works

### The Soup

A circular array of 50,000 instruction slots. Organisms live in contiguous regions and can read/write to the soup. Unoccupied slots are zeroed (nop0).

### Instructions

26 instructions including:
- `nop0`/`nop1` — no-ops, used as template markers for address resolution
- `adr`/`jmp`/`call`/`ret` — template-matched addressing and control flow
- `mal`/`mov`/`div` — memory allocation, instruction copying, and cell division
- Arithmetic and register operations (`incax`, `decax`, `subab`, `swap`, etc.)

Template matching works by complement: an `adr` followed by `nop0 nop1 nop0 nop1` searches the soup for the complement pattern `nop1 nop0 nop1 nop0`. This is how organisms locate their own boundaries and jump targets.

### The Ancestor

A hand-written 50-instruction self-replicating program. It:
1. Finds its own start (header: `nop1 nop1 nop1 nop1`)
2. Finds its own end (tail marker: `nop1 nop0 nop1 nop0`)
3. Computes its size
4. Allocates a child region (`mal`)
5. Copies itself instruction-by-instruction into the child
6. Divides (`div`), spawning a new organism
7. Jumps back to step 1

### Time-Slice Scheduler

Each organism receives CPU cycles proportional to its size — a 50-instruction organism gets 50 cycles per turn, a 25-instruction organism gets 25. This creates evolutionary pressure toward smaller, more efficient replicators.

### Mutation

- **Copy mutations**: During `mov`, there is a 1/1000 chance of writing a random instruction instead of the correct one
- **Cosmic rays**: Every 10,000 steps, a random instruction in the soup is replaced with a random value

### Reaper

When soup occupancy exceeds 80%, the reaper kills the worst organism (scored by error rate and age) and frees its memory.

## Differences from Original Tierra

This is a simplified implementation. Key differences from Tom Ray's original:

- **Simplified instruction set**: 26 instructions vs. the original's 32+
- **Inverted `ifz` semantics**: Skips next instruction when cx *is* zero (original skips when cx is *not* zero). The ancestor is written to match.
- **Simpler reaper**: Scores by error rate + age rather than using a sorted reaper queue
- **No separate read mutations**: Only has copy mutations and cosmic rays (original also mutates on instruction fetch)
- **`mal` allows up to 3x parent size**: Necessary because `adr` can find distant headers in the shared soup, causing legitimate size variation

## Configuration

Constants at the top of `main.zig`:

| Constant | Default | Description |
|---|---|---|
| `DEFAULTSIZE` | 50,000 | Soup size (instruction slots) |
| `DEFAULTMAXSTEPS` | 20,000,000 | Total instructions executed before stopping |
| `DEFAULTSTACKSIZE` | 10 | Stack depth per organism |
| `REAPER_THRESHOLD` | 80 | Occupancy % that triggers reaping |
| `COSMICRAYINTERVAL` | 10,000 | Steps between cosmic ray events |
| `MUTATIONODDS` | 1,000 | 1-in-N chance of copy mutation per `mov` |
