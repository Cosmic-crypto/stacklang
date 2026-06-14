# Stacklang

Stacklang is a stack-based programming language implemented in Zig.
It compiles `.stl` source files into optimized `.stlc` bytecode and executes them
on a lightweight virtual machine.

## Features

- Stack-oriented instruction set: Push, Pop, Dup, Add, Sub, Mul, Div, Pow, and more
- Compiled bytecode format (`.stlc`) for fast repeated execution
- Peephole optimizer with constant folding and dead code elimination
- Conditional and unconditional jumps for control flow
- Cross-compilation to Linux, macOS, and Windows (x86_64 and ARM64)

## Requirements

- [Zig](https://ziglang.org/download/) 0.15.2 or later

## Building

Build the native debug binary:

```bash
zig build
```

Build with optimizations:

```bash
zig build -Doptimize=ReleaseFast
```

Build release binaries for all supported platforms:

```bash
zig build release-all
```

Output binaries are placed in `zig-out/bin/`.

## Usage

Compile and run a Stacklang program:

```bash
./zig-out/bin/stacklang program.stl
```

This creates an optimized `program.stlc` bytecode file. Subsequent runs
with the same filename will load the precompiled bytecode directly,
skipping the compilation step.

To run precompiled bytecode:

```bash
./zig-out/bin/stacklang program.stlc
```

## Language Reference

Each line contains a single instruction. Comments begin with `#`.
Instructions that take an operand use a comma separator.

| Instruction     | Description                                     |
|-----------------|-------------------------------------------------|
| `Push, <int>`   | Push an integer onto the stack                  |
| `Pop`           | Remove the top element                          |
| `PopIdx, <idx>` | Remove the element at a given index             |
| `Dup`           | Duplicate the top element                       |
| `Add`           | Pop two values, push their sum                  |
| `Sub`           | Pop two values, push their difference           |
| `Mul`           | Pop two values, push their product              |
| `Div`           | Pop two values, push their quotient             |
| `Pow`           | Pop two values, push base raised to exponent    |
| `Print`         | Pop and print the top value                     |
| `PrintIdx, <i>` | Print the value at stack index `i`              |
| `PrintAll`      | Print all stack values                          |
| `Jmp, <line>`   | Unconditional jump to instruction at `<line>`   |
| `JmpIfZ, <line>`| Pop top; jump to `<line>` if it is zero         |
| `EnabDefPop`    | Toggle whether arithmetic operations pop operands |

### Example

```
Push, 3
Push, 4
Add
Print
```

Output: `7`

## Testing

Run the full test suite:

```bash
zig build test
```

## Project Structure

```
src/
  main.zig       -- Entry point
  compiler.zig   -- Source-to-bytecode compiler and peephole optimizer
  parser.zig     -- Line parser (command + optional operand)
  reader.zig     -- File reader with .stl/.stlc detection
  writer.zig     -- Bytecode writer
  vm.zig         -- Stack-based virtual machine
  root.zig       -- Library root (re-exports all modules)
build.zig        -- Build configuration with cross-compilation targets
compile-script.sh -- Convenience script for release builds
```

## License

MIT License. See the LICENSE file for details.
