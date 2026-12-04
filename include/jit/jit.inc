.ifndef JIT_JIT_INC
.equ JIT_JIT_INC, 1

# jit — Minimal runtime x86_64 machine-code emitter (System V AMD64 ABI)
# Condition codes for jit_jcc_rel32(rdi=buf, rsi=cc):
.equ JIT_CC_E,  0x04
.equ JIT_CC_NE, 0x05
.equ JIT_CC_L,  0x0c
.equ JIT_CC_GE, 0x0d
.equ JIT_CC_LE, 0x0e
.equ JIT_CC_G,  0x0f

# Append literal bytes in order. Use a buffer register that survives each call.
# Returns the last jit_emit_u8 status in %rax, with earlier writes preserved.
.macro jit_emit_u8s buffer, bytes:vararg
    .irp byte, \bytes
        movq  \buffer, %rdi
        movq  $\byte, %rsi
        call  jit_emit_u8
    .endr
.endm

# External symbols (linked via build/libjit.a or .asmr/lib/libjit.a):
#   jit_create(rdi=min_cap) -> rax = JitBuf* (RW mmap)
#   jit_finalize(rdi=buf) -> rax = fn_ptr (mprotect -> RX, strict W^X)
#   jit_destroy(rdi=buf) -> rax = 0
#   jit_pos(rdi=buf) -> rax = current byte offset
#   jit_emit_u8 / jit_emit_u32 / jit_emit_u64 / jit_emit_bytes
#   jit_mov_rax_rdi / jit_mov_rax_rsi / jit_mov_rax_imm64
#   jit_add_rax_rsi / jit_sub_rax_rsi / jit_imul_rax_rsi / jit_imul_rax_imm32
#   jit_cmp_rdi_rsi / jit_jmp_rel32 / jit_jcc_rel32 / jit_call_rel32 / jit_ret
#   jit_patch_rel32(buf, patch_off, target_off) uses an explicit target offset
#   jit_patch_here(buf, patch_off) uses the current output offset
#   jit_call2(rdi=fn_ptr, rsi=arg1, rdx=arg2) -> rax

.endif
