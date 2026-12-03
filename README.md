# `jit`

Minimal runtime x86_64 machine-code emitter library for Linux in **100% pure GAS assembly** (zero libc, strict W^X).

## Lifecycle & API (`include/jit.inc`)

1. `jit_create(min_cap)` — `mmap` RW page-aligned code buffer
2. Emit instructions (`jit_mov_rax_rdi`, `jit_add_rax_rsi`, `jit_imul_rax_imm32`, `jit_cmp_rdi_rsi`, `jit_jcc_rel32`, `jit_jmp_rel32`, `jit_patch_rel32`, `jit_ret`, `jit_emit_*`)
3. `jit_finalize(buf)` — `mprotect` to `PROT_READ | PROT_EXEC` (strict W^X) and return native function pointer
4. Invoke via `jit_call2(fn, a, b)` or direct `call *%rax`
5. `jit_destroy(buf)` — `munmap`

## Build & Test

```sh
asmr build
as -I include -I .asmr/include tests/test_jit.s -o build/test_jit.o
ld -nostdlib -static build/test_jit.o build/libjit.a -o build/test_jit
./build/test_jit
```

## Documentation

[Project documentation](https://asmrsh.github.io/jit/) is generated from the package manifest and assembly source. Run `asmr docs` to open the same reference locally.
