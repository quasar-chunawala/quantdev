---
title: "`lea` vs `imul`: step through x86-64 in your browser"
author: "`dev::author`"
date: "2026-12-18"
categories: [Assembly, x86-64]
toc: true
draft: true
toc-depth: 3
filters:
   - include-code-files
resources:
  - asmdbg.js
  - asmdbg.css
  - lea_imul.json
  - lea_imul.asm
---

# Introduction

Ask a C++ compiler to compute `5*x + 2*y + 7` and you will often find no multiply instruction in the output. You get one or two `lea`s instead. When it really has to multiply, it uses one of the *three* different forms of `imul`.

This post walks through a tiny NASM program that uses both. You don't have to take my word for what each instruction does: there is a debugger below, running in your browser. Step through the program and watch the registers, the flags and memory change.

# The program

`calc` follows the System V AMD64 calling convention. Its two arguments `x` and `y` arrive in `rdi` and `rsi`:

```{.nasm include="lea_imul.asm" code-line-numbers="true"}
```

# Try it

Set `x` and `y`, then press **Step** (or <kbd>n</kbd> when the debugger has focus). Click any instruction to set a breakpoint, then press **Continue** (<kbd>c</kbd>). **Back** (<kbd>p</kbd>) undoes one step.

Registers and flags that the last instruction changed are highlighted. In the memory table, a highlighted row was just written, and a tinted row differs from its initial value.

```{=html}
<link rel="stylesheet" href="asmdbg.css">
<div class="asmdbg" data-program="lea_imul.json"
     data-inputs="rdi=3,rsi=5"
     data-regs="rax,rbx,rcx,rdx,rsi,rdi,r8,r9,r10"
     data-watch="rdx:rax"></div>
<script src="asmdbg.js"></script>
```

The program is the exact machine code NASM produced from the listing above. The CPU is [Unicorn](https://www.unicorn-engine.org/), a QEMU-based emulator, compiled to WebAssembly by the [Unicorn.js](https://github.com/AlexAltea/unicorn.js) project. Nothing runs on a server.

# `lea`: the address calculator that does arithmetic

`lea dst, [mem]` (*load effective address*) evaluates the address expression of a memory operand and puts the *address itself* into `dst`. It never touches memory. An x86-64 address expression has the form

$$
\text{base} + \text{index} \times \text{scale} + \text{disp}, \qquad \text{scale} \in \{1, 2, 4, 8\}
$$

which is a perfectly good little arithmetic unit. With the defaults `x = 3`, `y = 5`:

| Line | Instruction | Computes | `rax`/`rcx` |
|---|---|---|---|
| 9 | `lea rax, [rdi + rdi*4]` | $x + 4x = 5x$ | 15 |
| 10 | `lea rax, [rax + rsi*2 + 7]` | $5x + 2y + 7$ | 32 |
| 11 | `lea rcx, [rsi + rsi*2]` | $3y$ | 15 |

Things to watch in the debugger:

1. **`lea` does not change the flags.** Line 8 (`cmp rdi, rsi`) computes $3 - 5$ and sets `CF`, `SF` and `AF`. Step over the three `lea`s: the flags stay lit. Compilers rely on this to schedule `lea` between a compare and the branch that consumes it.
2. **A three-input add in one instruction.** Line 10 adds a register, a scaled register and a constant, and writes to a destination that need not be one of the sources. `add` can do none of that.
3. **Multiplying by 3, 5 and 9 is free-ish.** `[r + r*2]`, `[r + r*4]` and `[r + r*8]` give $3r$, $5r$ and $9r$. Compilers chain two `lea`s for constants like $25 = 5 \times 5$ or $45 = 5 \times 9$.

## `lea` versus `mov` with the same operand

Lines 15 and 16 differ only in the mnemonic:

```nasm
mov   r8,  [rbx + 2*8]      ; r8  = table[2]  -> 30
lea   r9,  [rbx + 2*8]      ; r9  = &table[2] -> 0x401050
```

`mov` reads the qword at that address, while `lea` just hands you the address. In C++ terms, `mov` is `table[2]` and `lea` is `&table[2]`. Line 14 is `lea rbx, [rel table]`, a RIP-relative address. That's how position-independent code finds its data.

# `imul`: three forms

| Form | Example | Result | Flags |
|---|---|---|---|
| 3-operand | `imul rdx, rsi, 3` | `rdx = rsi * 3`, truncated to 64 bits | `CF = OF = 1` if the result didn't fit |
| 2-operand | `imul rax, rdx` | `rax = rax * rdx`, truncated to 64 bits | same |
| 1-operand | `imul r10` | `rdx:rax = rax * r10`, the **full 128-bit** product | `CF = OF = 1` if `rdx` is not just the sign extension of `rax` |

`SF`, `ZF`, `AF` and `PF` are *undefined* after `imul`. Whatever the emulator shows for them, don't rely on them.

Things to watch:

1. **Line 12 clears the `CF` that `cmp` set.** $3 \times 5 = 15$ fits easily, so `imul` resets `CF` and `OF`. This is the first instruction since line 8 that touches the flags.
2. **The 2-operand form is what you get for `a * b` in C++.** On line 13, $32 \times 15 = 480$. Line 17 then stores it into `table[5]`, and the memory row lights up.
3. **The 1-operand form widens.** Lines 18–20 compute $2^{62} \times 4 = 2^{64}$. That doesn't fit in 64 bits: `rax` becomes 0, `rdx` becomes 1, and `CF`/`OF` are set. The `rdx:rax` watch row shows the full 128-bit value, 18446744073709551616. This is how `__int128` multiplication and the "multiply by a magic constant" division trick work.

# Small things the debugger reveals

- **NASM optimized line 19.** `mov r10, 4` is encoded as `41 BA 04 00 00 00`, which is `mov r10d, 4`, a 6-byte instruction instead of 10 bytes. Writing a 32-bit register zero-extends into the full 64-bit register, so the result is the same. Watch `r10` become `0x0000000000000004`.
- **`lea` vs `imul` for $3y$.** Lines 11 and 12 produce the same value. On modern cores, a simple 2-component `lea` has 1-cycle latency, while `imul` has 3. That's why compilers prefer the `lea` form.

# Exercises

1. Set `y = 0x4000000000000000`. Which instruction first sets `OF`, and why does `lea` on line 11 silently wrap instead?
2. Set `x = y`. Which flags does `cmp` set now, and which instruction is the first to change them?
3. Set `x = -1`. Read `rax` after line 10 in both the hex and the signed-decimal column.

# How the widget is built

- `lea_imul.asm` is assembled with `nasm -f bin`. `scripts/nasm_to_json.py` reads NASM's listing file (`-l`) and writes `lea_imul.json`, which holds the raw bytes, the address of every instruction and the source line it came from:

  ```bash
  python3 scripts/nasm_to_json.py posts/lea-and-imul/lea_imul.asm --stop done
  ```

- `asmdbg.js` maps the bytes into a Unicorn x86-64 CPU and executes one instruction per **Step** (`emu_start(rip, stop, 0, 1)`). **Back** resets the CPU and replays $n-1$ steps; the program is deterministic, so that's exact. Memory writes are caught with a `HOOK_MEM_WRITE` hook.
- Any post can reuse it. Write a new `.asm` file, generate its JSON, and drop in a `<div class="asmdbg" data-program="...">`.
