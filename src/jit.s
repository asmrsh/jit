# src/jit.s — Pure x86_64 Linux GAS minimal runtime machine-code emitter
# Strict W^X lifecycle: mmap(RW) -> emit instructions -> mprotect(RX) -> call -> munmap.
#
# JitBuf header layout (at base of mmap page, code starts at base + 64):
#   +0  : code_base  (base + 64)
#   +8  : len        (emitted byte count)
#   +16 : cap        (mmap_size - 64)
#   +24 : mmap_size  (total page-aligned mmap length)

.include "asmr-reuse/gas-macros/.gas_comdat.inc"
.include "asmr-reuse/gas-macros/gas_mmap_rw.inc"
.include "linux/syscall.inc"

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
    linux_syscall0 $LINUX_MPROTECT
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
    linux_syscall0 $LINUX_MUNMAP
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

.macro emit_byte value, fail
    movq  8(%rdi), %rcx
    cmpq  16(%rdi), %rcx
    jae   \fail
    movq  0(%rdi), %rdx
    movb  \value, (%rdx,%rcx,1)
    incq  %rcx
    movq  %rcx, 8(%rdi)
.endm

# Check capacity and load the code buffer for a multi-byte write.
.macro emit_check_space width, fail
    movq  8(%rdi), %rcx
    leaq  \width(%rcx), %rax
    cmpq  16(%rdi), %rax
    ja    \fail
    movq  0(%rdi), %rdx
.endm

.macro emit_word width, store, value, fail
    emit_check_space \width, \fail
    \store \value, (%rdx,%rcx,1)
    movq  %rax, 8(%rdi)
.endm

.macro emit_rex opcode, modrm, fail
    emit_check_space 3, \fail
    movb  $0x48, 0(%rdx,%rcx,1)
    movb  $\opcode, 1(%rdx,%rcx,1)
    movb  $\modrm, 2(%rdx,%rcx,1)
    movq  %rax, 8(%rdi)
.endm

# Return on success, or set -1 and fall through to the caller's ret.
.macro emit_result
    ret
9:
    movq  $-1, %rax
.endm

# Finish an emitter whose success value is zero.
.macro emit_success
    xorq  %rax, %rax
    emit_result
.endm

.macro emit_rex_result opcode, modrm
    emit_rex \opcode, \modrm, 9f
    emit_success
.endm

.gas_comdat jit_emit_u8
.globl jit_emit_u8
jit_emit_u8: # asmr-api: in: rdi, rsi | clobber: rax, rcx, rdx | ret: rax
    emit_byte %sil, 9f
    emit_success
    ret

.gas_comdat jit_emit_u32
.globl jit_emit_u32
jit_emit_u32: # asmr-api: in: rdi, rsi | clobber: rax, rcx, rdx | ret: rax
    emit_word 4, movl, %esi, 9f
    emit_success
    ret

.gas_comdat jit_emit_u64
.globl jit_emit_u64
jit_emit_u64: # asmr-api: in: rdi, rsi | clobber: rax, rcx, rdx | ret: rax
    emit_word 8, movq, %rsi, 9f
    emit_success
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

# Fixed-width instructions expand into independent objects.
.gas_comdat jit_mov_rax_rdi
.globl jit_mov_rax_rdi
jit_mov_rax_rdi: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_rex_result 0x89, 0xf8
    ret

.gas_comdat jit_mov_rax_rsi
.globl jit_mov_rax_rsi
jit_mov_rax_rsi: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_rex_result 0x89, 0xf0
    ret

.gas_comdat jit_add_rax_rsi
.globl jit_add_rax_rsi
jit_add_rax_rsi: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_rex_result 0x01, 0xf0
    ret

.gas_comdat jit_sub_rax_rsi
.globl jit_sub_rax_rsi
jit_sub_rax_rsi: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_rex_result 0x29, 0xf0
    ret

.gas_comdat jit_cmp_rdi_rsi
.globl jit_cmp_rdi_rsi
jit_cmp_rdi_rsi: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_rex_result 0x39, 0xf7
    ret

# These instruction emitters return the final write status. Each earlier write
# can succeed or fail independently, preserving the existing partial writes.
.gas_comdat jit_mov_rax_imm64
.globl jit_mov_rax_imm64
jit_mov_rax_imm64: # asmr-api: in: rdi, rsi | clobber: rax, rcx, rdx | ret: rax
    emit_byte $0x48, 1f
1:
    emit_byte $0xb8, 2f
2:
    emit_word 8, movq, %rsi, 9f
    emit_success
    ret

.gas_comdat jit_imul_rax_rsi
.globl jit_imul_rax_rsi
jit_imul_rax_rsi: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_rex 0x0f, 0xaf, 1f
1:
    emit_byte $0xc6, 9f
    emit_success
    ret

.gas_comdat jit_imul_rax_imm32
.globl jit_imul_rax_imm32
jit_imul_rax_imm32: # asmr-api: in: rdi, rsi | clobber: rax, rcx, rdx | ret: rax
    emit_rex 0x69, 0xc0, 1f
1:
    emit_word 4, movl, %esi, 9f
    emit_success
    ret

.macro emit_rel32_placeholder
    movq  8(%rdi), %r8
    emit_word 4, movl, $0, 9f
    movq  %r8, %rax
    emit_result
.endm

# jit_jmp_rel32(rdi=buf) -> rax = patch_offset of rel32 placeholder (or -1)
.gas_comdat jit_jmp_rel32
.globl jit_jmp_rel32
jit_jmp_rel32: # asmr-api: in: rdi | clobber: rax, rcx, rdx, r8 | ret: rax
    emit_byte $0xe9, 9f
    emit_rel32_placeholder
    ret

# jit_call_rel32(rdi=buf) -> rax = patch_offset of rel32 placeholder (or -1)
.gas_comdat jit_call_rel32
.globl jit_call_rel32
jit_call_rel32: # asmr-api: in: rdi | clobber: rax, rcx, rdx, r8 | ret: rax
    emit_byte $0xe8, 9f
    emit_rel32_placeholder
    ret

# jit_jcc_rel32(rdi=buf, rsi=cc) -> rax = patch_offset of rel32 placeholder (or -1)
.gas_comdat jit_jcc_rel32
.globl jit_jcc_rel32
jit_jcc_rel32: # asmr-api: in: rdi, rsi | clobber: rax, rcx, rdx, rsi, r8 | ret: rax
    emit_byte $0x0f, 9f
    orb   $0x80, %sil
    emit_byte %sil, 9f
    emit_rel32_placeholder
    ret

# jit_patch_rel32(rdi=buf, rsi=patch_off, rdx=target_off) -> rax = 0 ok

.gas_comdat jit_patch_rel32
.globl jit_patch_rel32
jit_patch_rel32: # asmr-api: in: rdi, rsi, rdx | clobber: rax, rcx, r8 | ret: rax
    movq  8(%rdi), %rcx
    subq  $4, %rcx
    jb    9f
    cmpq  %rcx, %rsi
    ja    9f
    movq  %rdx, %rax
    leaq  4(%rsi), %rcx
    subq  %rcx, %rax            # rel32 = target_off - (patch_off + 4)
    movq  0(%rdi), %r8
    movl  %eax, (%r8,%rsi,1)
    emit_success
    ret

# jit_patch_here(rdi=buf, rsi=patch_off) -> rax = 0 or -1
.gas_comdat jit_patch_here
.globl jit_patch_here
jit_patch_here:
    movq  8(%rdi), %rdx
    jmp   jit_patch_rel32

.gas_comdat jit_ret
.globl jit_ret
jit_ret: # asmr-api: in: rdi | clobber: rax, rcx, rdx | ret: rax
    emit_byte $0xc3, 9f
    emit_success
    ret

# jit_call2(rdi=fn_ptr, rsi=arg1, rdx=arg2) -> rax

.gas_comdat jit_call2
.globl jit_call2
jit_call2:
    movq  %rdi, %rax
    movq  %rsi, %rdi
    movq  %rdx, %rsi
    jmp   *%rax
