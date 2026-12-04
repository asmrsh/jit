# tests/test_jit.s — Dynamically emits 2 native x86_64 functions:
#   1) f1(a, b) = (a + b) * 3        (arithmetic)
#   2) f2(a, b) = (a >= b ? a : b)   (conditional branch + jit_patch_rel32)
# Finalizes each to RX (W^X), invokes via SysV ABI, verifies results, and destroys.

.include "asmr-reuse/gas-macros/gas_ascii_len.inc"
.include "jit.inc"
.include "asmr-reuse/std/std_write.inc"
.include "asmr-reuse/std/std_exit.inc"

.section .rodata
gas_ascii_len msg_ok, "✓ jit test passed: emitted & executed arithmetic f1(a,b)=(a+b)*3 and branching f2(a,b)=max(a,b) under W^X\n"

gas_ascii_len msg_fail, "✗ jit test FAILED\n"

.section .data
.balign 8
full_buffer:
    .quad canary, 0, 0, 0
canary:
    .quad 0x12345678

.section .text

.macro expect_eq expected, actual=%rax
    cmpq \expected, \actual
    jne  .Lfail
.endm

.macro expect_success
    testq %rax, %rax
    jnz   .Lfail
.endm

.globl _start
_start:
    # A buffer with zero capacity rejects writes and out-of-range patches.
    .irp emit, jit_emit_u8, jit_emit_u32, jit_emit_u64, jit_add_rax_rsi, jit_patch_rel32
        leaq  full_buffer(%rip), %rdi
        xorq  %rsi, %rsi
        xorq  %rdx, %rdx
        call  \emit
        expect_eq $-1
    .endr
    expect_eq $0, full_buffer+8(%rip)
    expect_eq $0x12345678, canary(%rip)

    # The branch prefix fits, but its displacement does not.
    movq  $1, full_buffer+16(%rip)
    leaq  full_buffer(%rip), %rdi
    call  jit_jmp_rel32
    expect_eq $-1
    expect_eq $1, full_buffer+8(%rip)
    expect_eq $0x123456e9, canary(%rip)

    # With one byte left, imul's three-byte prefix fails but its last byte fits.
    movq  $0, full_buffer+8(%rip)
    movq  $0x12345678, canary(%rip)
    leaq  full_buffer(%rip), %rdi
    call  jit_imul_rax_rsi
    expect_success
    expect_eq $1, full_buffer+8(%rip)
    expect_eq $0x123456c6, canary(%rip)

    # mov imm64 can emit both opcode bytes even when its immediate will not fit.
    movq  $0, full_buffer+8(%rip)
    movq  $2, full_buffer+16(%rip)
    movq  $0x12345678, canary(%rip)
    leaq  full_buffer(%rip), %rdi
    movq  $1, %rsi
    call  jit_mov_rax_imm64
    expect_eq $-1
    expect_eq $2, full_buffer+8(%rip)
    expect_eq $0x1234b848, canary(%rip)

    # A wrapping count must fail before copying or moving the cursor.
    leaq  full_buffer(%rip), %rdi
    xorq  %rsi, %rsi
    movq  $-1, %rdx
    call  jit_emit_bytes
    expect_eq $-1
    expect_eq $2, full_buffer+8(%rip)
    expect_eq $0x1234b848, canary(%rip)

    # Append one byte at the cursor and preserve the original arguments.
    movq  $3, full_buffer+16(%rip)
    leaq  canary+1(%rip), %rsi
    movq  $1, %rdx
    call  jit_emit_bytes
    expect_success
    leaq  full_buffer(%rip), %rax
    expect_eq %rax, %rdi
    leaq  canary+1(%rip), %rax
    expect_eq %rax, %rsi
    expect_eq $1, %rdx
    expect_eq $3, full_buffer+8(%rip)
    expect_eq $0x12b8b848, canary(%rip)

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
    expect_eq $42

    # f1(-5, 12) == 21
    movq  %r13, %rdi
    movq  $-5, %rsi
    movq  $12, %rdx
    call  jit_call2
    expect_eq $21

    movq  %r12, %rdi
    call  jit_destroy
    expect_success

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
    movq  %r14, %rsi
    call  jit_patch_here

    movq  %r12, %rdi
    call  jit_mov_rax_rdi

    # Ldone:
    movq  %r12, %rdi
    movq  %r15, %rsi
    call  jit_patch_here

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
    expect_eq $99

    # max(123, 45) == 123
    movq  %r13, %rdi
    movq  $123, %rsi
    movq  $45, %rdx
    call  jit_call2
    expect_eq $123

    # max(-10, -2) == -2
    movq  %r13, %rdi
    movq  $-10, %rsi
    movq  $-2, %rdx
    call  jit_call2
    expect_eq $-2

    movq  %r12, %rdi
    call  jit_destroy
    expect_success

    # A forward call returns through the emitted caller to report 42.
    movq  $4096, %rdi
    call  jit_create
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r12
    movq  %r12, %rdi
    call  jit_call_rel32
    expect_eq $1
    movq  %rax, %r14
    call  jit_ret
    movq  %r14, %rsi
    call  jit_patch_here
    expect_success
    movq  $42, %rsi
    call  jit_mov_rax_imm64
    call  jit_ret
    call  jit_finalize
    testq %rax, %rax
    jz    .Lfail
    call  *%rax
    expect_eq $42
    movq  %r12, %rdi
    call  jit_destroy

    std_write $1, msg_ok, $msg_ok_len
    std_exit $0

.Lfail:
    std_write $2, msg_fail, $msg_fail_len
    std_exit $1
