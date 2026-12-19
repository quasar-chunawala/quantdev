; lea_imul.asm -- calc(x, y) for the in-browser debugger
;   System V AMD64 ABI: x arrives in rdi, y in rsi.
;   Assemble: nasm -f bin -l lea_imul.lst -o lea_imul.bin lea_imul.asm
bits 64
org  0x401000

calc:
    cmp   rdi, rsi              ; set some flags we can watch
    lea   rax, [rdi + rdi*4]    ; rax = 5*x       (flags untouched)
    lea   rax, [rax + rsi*2 + 7]; rax = 5*x + 2*y + 7
    lea   rcx, [rsi + rsi*2]    ; rcx = 3*y       via lea
    imul  rdx, rsi, 3           ; rdx = 3*y       via imul (3-operand)
    imul  rax, rdx              ; rax = rax * rdx (2-operand)
    lea   rbx, [rel table]      ; rbx = &table    (address only, no load)
    mov   r8,  [rbx + 2*8]      ; r8  = table[2]  (this one does load)
    lea   r9,  [rbx + 2*8]      ; r9  = &table[2]
    mov   [rbx + 5*8], rax      ; table[5] = rax
    mov   rax, 0x4000000000000000
    mov   r10, 4
    imul  r10                   ; rdx:rax = rax * r10 (1-operand, 128-bit)
done:
    nop

align 8
table:  dq 10, 20, 30, 40, 50, 0, 0, 0
