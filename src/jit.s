# src/jit.s — Pure x86_64 Linux GAS minimal runtime machine-code emitter
# Strict W^X lifecycle: mmap(RW) -> emit instructions -> mprotect(RX) -> call -> munmap.
#
# JitBuf header layout (at base of mmap page, code starts at base + 64):
#   +0  : code_base  (base + 64)
#   +8  : len        (emitted byte count)
#   +16 : cap        (mmap_size - 64)
#   +24 : mmap_size  (total page-aligned mmap length)

.include "gas-macros/equ.inc"
.include "gas-macros/elf.inc"
.include "gas-macros/mmap.inc"

gas_enum JIT_SYS_, 10, MPROTECT, MUNMAP
.equ JIT_PROT_RX,       5        # PROT_READ | PROT_EXEC
.equ JIT_HDR_SIZE,      64

# ============================================================================
# jit_create(rdi=min_cap) -> rax = JitBuf* (or 0 on error)
# ============================================================================
.gas_comdat jit_create
.globl jit_create
jit_create:
    pushq %rbx
    movq  %rdi, %rbx
    addq  $JIT_HDR_SIZE, %rbx
    cmpq  $4096, %rbx
    jae   .Ljc_align
    movq  $4096, %rbx
.Ljc_align:
    addq  $4095, %rbx
    andq  $-4096, %rbx

    gas_mmap_rw %rbx
    cmpq  $-4095, %rax
    jae   .Ljc_fail

    leaq  JIT_HDR_SIZE(%rax), %rcx
    movq  %rcx, 0(%rax)         # code_base
    movq  $0, 8(%rax)           # len = 0
    movq  %rbx, %rdx
    subq  $JIT_HDR_SIZE, %rdx
    movq  %rdx, 16(%rax)        # cap
    movq  %rbx, 24(%rax)        # mmap_size
    popq  %rbx
    ret
.Ljc_fail:
    xorq  %rax, %rax
    popq  %rbx
    ret

# ============================================================================
# jit_finalize(rdi=buf) -> rax = fn_ptr (or 0 on mprotect error)
# Switches page permissions RW -> RX (strict W^X) and returns code_base.
# ============================================================================
.gas_comdat jit_finalize
.globl jit_finalize
jit_finalize:
    pushq %r12
    movq  %rdi, %r12
    movq  24(%r12), %rsi        # mmap_size
    movq  $JIT_PROT_RX, %rdx
    movq  $JIT_SYS_MPROTECT, %rax
    syscall
    testq %rax, %rax
    js    .Ljf_fail
    movq  0(%r12), %rax         # code_base
    popq  %r12
    ret
.Ljf_fail:
    xorq  %rax, %rax
    popq  %r12
    ret

# ============================================================================
# jit_destroy(rdi=buf) -> rax = 0 on success
# ============================================================================
.gas_comdat jit_destroy
.globl jit_destroy
jit_destroy:
    testq %rdi, %rdi
    jz    .Ljd_ok
    movq  24(%rdi), %rsi        # mmap_size
    movq  $JIT_SYS_MUNMAP, %rax
    syscall
    ret
.Ljd_ok:
    xorq  %rax, %rax
    ret

# ============================================================================
# jit_pos(rdi=buf) -> rax = current byte offset
# ============================================================================
.gas_comdat jit_pos
.globl jit_pos
jit_pos:
    movq  8(%rdi), %rax
    ret

.macro byte_end
    movq  8(%rdi), %rcx
    cmpq  16(%rdi), %rcx
.endm

.macro store_byte
    movq  0(%rdi), %rdx
    movb  %sil, (%rdx,%rcx,1)
    incq  %rcx
    movq  %rcx, 8(%rdi)
.endm

.macro word_end width
    movq  8(%rdi), %rcx
    leaq  \width(%rcx), %rax
    cmpq  16(%rdi), %rax
.endm

.macro store_word store, value
    movq  0(%rdi), %rdx
    \store \value, (%rdx,%rcx,1)
    movq  %rax, 8(%rdi)
.endm

.macro rex_bytes opcode, modrm
    movq  $\opcode, %rdx
    movq  $\modrm, %rcx
.endm

# ============================================================================
# Low-level emitters: jit_emit_u8, jit_emit_u32, jit_emit_u64, jit_emit_bytes
# ============================================================================
.gas_comdat jit_emit_u8
.globl jit_emit_u8
jit_emit_u8:
    byte_end
    jae   9f
    store_byte
    xorq  %rax, %rax
    ret
9:
    movq  $-1, %rax
    ret

.gas_comdat jit_emit_u32
.globl jit_emit_u32
jit_emit_u32:
    word_end 4
    ja    9f
    store_word movl, %esi
    xorq  %rax, %rax
    ret
9:
    movq  $-1, %rax
    ret

.gas_comdat jit_emit_u64
.globl jit_emit_u64
jit_emit_u64:
    word_end 8
    ja    9f
    store_word movq, %rsi
    xorq  %rax, %rax
    ret
9:
    movq  $-1, %rax
    ret

.gas_comdat jit_emit_bytes
.globl jit_emit_bytes
jit_emit_bytes:
    movq  8(%rdi), %rcx
    leaq  (%rcx,%rdx,1), %rax
    cmpq  16(%rdi), %rax
    ja    9f
    movq  0(%rdi), %r8
    addq  %rcx, %r8
    movq  %rax, 8(%rdi)
    xorq  %rcx, %rcx
.Ljeb_loop:
    cmpq  %rdx, %rcx
    jae   .Ljeb_done
    movzbl (%rsi,%rcx,1), %eax
    movb  %al, (%r8,%rcx,1)
    incq  %rcx
    jmp   .Ljeb_loop
.Ljeb_done:
    xorq  %rax, %rax
    ret

9:
    movq  $-1, %rax
    ret

.macro write_rex
    movq  8(%rdi), %r8
    leaq  3(%r8), %rax
    cmpq  16(%rdi), %rax
    ja    9f
    movq  0(%rdi), %r9
    movb  $0x48, 0(%r9,%r8,1)
    movb  %dl, 1(%r9,%r8,1)
    movb  %cl, 2(%r9,%r8,1)
    movq  %rax, 8(%rdi)
    xorq  %rax, %rax
.endm

# Fixed-width register instructions share one small emitter.
.gas_comdat jit_mov_rax_rdi
.Lrex_fixed:
    write_rex
    ret
9:
    movq  $-1, %rax
    ret

.globl jit_mov_rax_rdi
jit_mov_rax_rdi:
    rex_bytes 0x89, 0xf8
    jmp   .Lrex_fixed

.globl jit_mov_rax_rsi
jit_mov_rax_rsi:
    rex_bytes 0x89, 0xf0
    jmp   .Lrex_fixed

.globl jit_add_rax_rsi
jit_add_rax_rsi:
    rex_bytes 0x01, 0xf0
    jmp   .Lrex_fixed

.globl jit_sub_rax_rsi
jit_sub_rax_rsi:
    rex_bytes 0x29, 0xf0
    jmp   .Lrex_fixed

.globl jit_cmp_rdi_rsi
jit_cmp_rdi_rsi:
    rex_bytes 0x39, 0xf7
    jmp   .Lrex_fixed

.macro write_local_word width, store, value
    word_end \width
    ja    9f
    store_word \store, \value
    xorq  %rax, %rax
.endm

# Multi-step instructions share local writers. This keeps their common
# implementation in one download and preserves partial writes on overflow.
.gas_comdat jit_mov_rax_imm64
.Lrex_multi:
    write_rex
    ret
9:
    movq  $-1, %rax
    ret

.Lmulti_emit_u8:
    byte_end
    jae   9f
    store_byte
    xorq  %rax, %rax
    ret
9:
    movq  $-1, %rax
    ret

.Lmulti_emit_u32:
    write_local_word 4, movl, %esi
    ret
9:
    movq  $-1, %rax
    ret

.Lmulti_emit_u64:
    write_local_word 8, movq, %rsi
    ret
9:
    movq  $-1, %rax
    ret

.globl jit_mov_rax_imm64
jit_mov_rax_imm64:
    pushq %r12
    pushq %r13
    movq  %rdi, %r12
    movq  %rsi, %r13
    movq  $0x48, %rsi
    call  .Lmulti_emit_u8
    movq  %r12, %rdi
    movq  $0xb8, %rsi
    call  .Lmulti_emit_u8
    movq  %r12, %rdi
    movq  %r13, %rsi
    call  .Lmulti_emit_u64
    popq  %r13
    popq  %r12
    ret

.globl jit_imul_rax_rsi
jit_imul_rax_rsi:
    pushq %r12
    movq  %rdi, %r12
    rex_bytes 0x0f, 0xaf
    call  .Lrex_multi
    movq  %r12, %rdi
    movq  $0xc6, %rsi
    call  .Lmulti_emit_u8
    popq  %r12
    ret

.globl jit_imul_rax_imm32
jit_imul_rax_imm32:
    pushq %r12
    pushq %r13
    movq  %rdi, %r12
    movq  %rsi, %r13
    rex_bytes 0x69, 0xc0
    call  .Lrex_multi
    movq  %r12, %rdi
    movq  %r13, %rsi
    call  .Lmulti_emit_u32
    popq  %r13
    popq  %r12
    ret

# jit_jmp_rel32(rdi=buf) -> rax = patch_offset of rel32 placeholder (or -1)
.globl jit_jmp_rel32
jit_jmp_rel32:
    pushq %r12
    pushq %r13
    movq  %rdi, %r12
    movq  $0xe9, %rsi
    call  .Lmulti_emit_u8
    testq %rax, %rax
    js    .Ljj_err
    movq  8(%r12), %r13         # patch_offset
    movq  %r12, %rdi
    xorq  %rsi, %rsi
    call  .Lmulti_emit_u32
    testq %rax, %rax
    js    .Ljj_err
    movq  %r13, %rax
.Ljj_done:
    popq  %r13
    popq  %r12
    ret
.Ljj_err:
    movq  $-1, %rax
    jmp   .Ljj_done

# jit_jcc_rel32(rdi=buf, rsi=cc) -> rax = patch_offset of rel32 placeholder (or -1)

.globl jit_jcc_rel32
jit_jcc_rel32:
    pushq %r12
    pushq %r13
    pushq %r14
    movq  %rdi, %r12
    movq  %rsi, %r14
    orq   $0x80, %r14
    movq  $0x0f, %rsi
    call  .Lmulti_emit_u8
    testq %rax, %rax
    js    .Ljcc_err
    movq  %r12, %rdi
    movq  %r14, %rsi
    call  .Lmulti_emit_u8
    testq %rax, %rax
    js    .Ljcc_err
    movq  8(%r12), %r13         # patch_offset
    movq  %r12, %rdi
    xorq  %rsi, %rsi
    call  .Lmulti_emit_u32
    testq %rax, %rax
    js    .Ljcc_err
    movq  %r13, %rax
.Ljcc_done:
    popq  %r14
    popq  %r13
    popq  %r12
    ret
.Ljcc_err:
    movq  $-1, %rax
    jmp   .Ljcc_done

# jit_patch_rel32(rdi=buf, rsi=patch_off, rdx=target_off) -> rax = 0 ok

.gas_comdat jit_patch_rel32
.globl jit_patch_rel32
jit_patch_rel32:
    leaq  4(%rsi), %rcx
    cmpq  8(%rdi), %rcx
    ja    9f
    movq  %rdx, %rax
    subq  %rcx, %rax            # rel32 = target_off - (patch_off + 4)
    movq  0(%rdi), %r8
    movl  %eax, (%r8,%rsi,1)
    xorq  %rax, %rax
    ret
9:
    movq  $-1, %rax
    ret

.gas_comdat jit_ret
.globl jit_ret
jit_ret:
    movq  $0xc3, %rsi
    byte_end
    jae   9f
    store_byte
    xorq  %rax, %rax
    ret
9:
    movq  $-1, %rax
    ret

# jit_call2(rdi=fn_ptr, rsi=arg1, rdx=arg2) -> rax

.gas_comdat jit_call2
.globl jit_call2
jit_call2:
    movq  %rdi, %rax
    movq  %rsi, %rdi
    movq  %rdx, %rsi
    jmp   *%rax
