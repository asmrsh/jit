# `jit`

<!-- readmeter:views -->
![README](https://github.com/LIghtJUNction/gh-readmeter/releases/download/portfolio-readmeters/repo-1479895918.gif)![README views (estimated)](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.github.com%2Frepos%2FLIghtJUNction%2Fgh-readmeter%2Freleases%2Fassets%2F872180790&query=%24.download_count&label=README%20%E6%9F%A5%E7%9C%8B%E6%AC%A1%E6%95%B0%EF%BC%88%E4%BC%B0%E7%AE%97%EF%BC%89&style=flat-square&labelColor=24292f&color=087f70)
<!-- /readmeter:views -->

Minimal runtime x86_64 machine-code emitter library for Linux in **100% pure GAS assembly** (zero libc, strict W^X).

## Lifecycle & API (`include/jit.inc`)

1. `jit_create(min_cap)` — `mmap` RW page-aligned code buffer
2. Emit instructions. `jit_call_rel32`, `jit_jmp_rel32`, and `jit_jcc_rel32`
   reserve a relative displacement and return its offset. Use
   `jit_patch_here(buf, patch_off)` to target the current output position or
   `jit_patch_rel32(buf, patch_off, target_off)` for an explicit position.
3. `jit_finalize(buf)` — `mprotect` to `PROT_READ | PROT_EXEC` (strict W^X) and return native function pointer
4. Invoke via `jit_call2(fn, a, b)` or direct `call *%rax`
5. `jit_destroy(buf)` — `munmap`

Import just the emitters you call with `asmr reuse add jit::jit_call_rel32 jit::jit_patch_here`.

`jit_emit_u8s %r12, 0x48, 0x89, 0xf8` appends literal bytes through
`jit_emit_u8`. Supply a buffer register that survives the calls. The macro
preserves successful earlier writes and returns the final write status in
`%rax`. The sparse macro needs only `jit_emit_u8`.

## Build & Test

```sh
asmr build
as -I include -I .asmr/include tests/test_jit.s -o build/test_jit.o
ld -nostdlib -static build/test_jit.o build/libjit.a -o build/test_jit
./build/test_jit
```

## Documentation

[Project documentation](https://asmrsh.github.io/jit/) is generated from the package manifest and assembly source. Run `asmr docs` to open the same reference locally.
