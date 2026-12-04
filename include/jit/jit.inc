.ifndef JIT_JIT_INC
.equ JIT_JIT_INC, 1
.include "gas-macros/equ.inc"

# jit — Minimal runtime x86_64 machine-code emitter (System V AMD64 ABI)
# Condition codes for jit_jcc_rel32(rdi=buf, rsi=cc):
gas_equ JIT_, "CC_E, 0x04", "CC_NE, 0x05", "CC_L, 0x0c", "CC_GE, 0x0d", "CC_LE, 0x0e", "CC_G, 0x0f"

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
