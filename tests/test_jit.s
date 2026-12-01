# tests/test_jit.s — Dynamically emits 2 native x86_64 functions:
#   1) f1(a, b) = (a + b) * 3        (arithmetic)
#   2) f2(a, b) = (a >= b ? a : b)   (conditional branch + jit_patch_rel32)
# Finalizes each to RX (W^X), invokes via SysV ABI, verifies results, and destroys.

.include "jit.inc"

.section .rodata
msg_ok:
    .ascii "✓ jit test passed: emitted & executed arithmetic f1(a,b)=(a+b)*3 and branching f2(a,b)=max(a,b) under W^X\n"
.equ msg_ok_len, . - msg_ok

msg_fail:
    .ascii "✗ jit test FAILED\n"
.equ msg_fail_len, . - msg_fail

.section .text
.globl _start
_start:
    # === Function 1: f1(a, b) = (a + b) * 3 ===
    movq  $4096, %rdi
    call  jit_create
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r12

    movq  %r12, %rdi
    call  jit_mov_rax_rdi
    movq  %r12, %rdi
    call  jit_add_rax_rsi
    movq  %r12, %rdi
    movq  $3, %rsi
    call  jit_imul_rax_imm32
    movq  %r12, %rdi
    call  jit_ret

    movq  %r12, %rdi
    call  jit_finalize
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r13            # fn1

    # f1(10, 4) == 42
    movq  %r13, %rdi
    movq  $10, %rsi
    movq  $4, %rdx
    call  jit_call2
    cmpq  $42, %rax
    jne   .Lfail

    # f1(-5, 12) == 21
    movq  %r13, %rdi
    movq  $-5, %rsi
    movq  $12, %rdx
    call  jit_call2
    cmpq  $21, %rax
    jne   .Lfail

    movq  %r12, %rdi
    call  jit_destroy
    testq %rax, %rax
    jnz   .Lfail

    # === Function 2: f2(a, b) = max(a, b) ===
    movq  $4096, %rdi
    call  jit_create
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r12

    movq  %r12, %rdi
    call  jit_cmp_rdi_rsi

    movq  %r12, %rdi
    movq  $JIT_CC_GE, %rsi
    call  jit_jcc_rel32
    movq  %rax, %r14            # jge_patch -> Lret_a

    # else branch: return b (rsi)
    movq  %r12, %rdi
    call  jit_mov_rax_rsi
    movq  %r12, %rdi
    call  jit_jmp_rel32
    movq  %rax, %r15            # jmp_patch -> Ldone

    # Lret_a:
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  %r14, %rsi
    call  jit_patch_rel32

    movq  %r12, %rdi
    call  jit_mov_rax_rdi

    # Ldone:
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  %r15, %rsi
    call  jit_patch_rel32

    movq  %r12, %rdi
    call  jit_ret

    movq  %r12, %rdi
    call  jit_finalize
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r13            # fn2

    # max(7, 99) == 99
    movq  %r13, %rdi
    movq  $7, %rsi
    movq  $99, %rdx
    call  jit_call2
    cmpq  $99, %rax
    jne   .Lfail

    # max(123, 45) == 123
    movq  %r13, %rdi
    movq  $123, %rsi
    movq  $45, %rdx
    call  jit_call2
    cmpq  $123, %rax
    jne   .Lfail

    # max(-10, -2) == -2
    movq  %r13, %rdi
    movq  $-10, %rsi
    movq  $-2, %rdx
    call  jit_call2
    cmpq  $-2, %rax
    jne   .Lfail

    movq  %r12, %rdi
    call  jit_destroy
    testq %rax, %rax
    jnz   .Lfail

    movq  $1, %rax
    movq  $1, %rdi
    leaq  msg_ok(%rip), %rsi
    movq  $msg_ok_len, %rdx
    syscall
    movq  $60, %rax
    xorq  %rdi, %rdi
    syscall

.Lfail:
    movq  $1, %rax
    movq  $2, %rdi
    leaq  msg_fail(%rip), %rsi
    movq  $msg_fail_len, %rdx
    syscall
    movq  $60, %rax
    movq  $1, %rdi
    syscall
