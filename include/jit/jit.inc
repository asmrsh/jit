.ifndef JIT_JIT_INC
.equ JIT_JIT_INC, 1
.include "gas-macros/equ.inc"

gas_equ JIT_, "CC_E, 0x04", "CC_NE, 0x05", "CC_L, 0x0c", "CC_GE, 0x0d", "CC_LE, 0x0e", "CC_G, 0x0f"

.endif
