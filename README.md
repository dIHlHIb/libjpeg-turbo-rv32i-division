# Scalar JPEG compression on a simulated RV32I core

**Most of the speedup comes from the long-known division used by the Independent JPEG Group (IJG).** On four small images, the full patch for libjpeg-turbo 3.2.2 gave a 4.74× to 5.40× speedup over the original scalar encoder on a simulated PicoRV32 without a multiplier or divider. Guarded division alone accounts for 98.1% to 98.9% of the cycles saved. The extra changes cut the remaining cycles by 4.6% to 6.6%. The JPEG bytes matched in all four tests.

These figures use GCC 16.2.0 with `-O3 -funroll-loops`, the default serial shifter and zero added memory waits. On a separate 32×32 crop the extra changes mattered much more with GCC `-Os` or Clang. They saved 60.9% to 64.7% of the cycles left after division. We have no board timings.

## What was measured

Each image used 8-bit colour, quality 75, 4:2:0 sampling and the accurate integer discrete cosine transform (DCT). Counts are simulated clock cycles. The speedup divides the original count by the mode 2 count. The last column gives the percentage change from mode 1 to mode 2.

| Image, quality 75, 4:2:0 | Unmodified | Mode 1 (known division) | Mode 2 (full patch) | Speedup | Mode 2 against mode 1 |
|---|---:|---:|---:|---:|---:|
| `shira_bird8.bmp`, 192×144 | 98,266,597 | 20,561,633 | 19,332,570 | 5.08× | −6.0 % |
| `vgl_6434_0018a.bmp`, 119×96 | 42,982,021 | 9,188,900 | 8,645,028 | 4.97× | −5.9 % |
| `vgl_6548_0026a.bmp`, 128×95 | 45,052,345 | 10,170,414 | 9,499,220 | 4.74× | −6.6 % |
| `testorig.ppm`, 227×149 | 127,144,012 | 24,672,147 | 23,545,591 | 5.40× | −4.6 % |

For `shira_bird8.bmp`, division saved 77,704,964 cycles. Mode 2 saved another 1,229,063. Each build produced the same 8,103 bytes in the recorded comparison.

## Why the compiler matters

The DCT turns a block of pixels into 64 coefficients. Quantization rounds each coefficient after scaling it down. The original scalar 8-bit implementation multiplies by a stored reciprocal, taking a 64-bit product of two 32-bit values. The tested RV32I GCC build calls a software routine, `__muldi3`, for each such product.

- **Mode 1** uses ordinary integer division and skips it when the quotient would be zero. The Independent JPEG Group's software and libjpeg-turbo's scalar 12-bit path already use this idea.
- **Mode 2** also subtracts for small nonzero quotients (1 through 7). In the accurate integer DCT it replaces multiplication by 12 constants with sequences of shifts, additions and subtractions.

At `-O2` and `-O3`, GCC 16.2 already expands those constants without calls to `__mulsi3`. GCC `-Os` leaves 20 such call sites and Clang 23.1.6 leaves 24 in the tested builds. Mode 2 removes them. Both extra changes were measured together, so their individual contributions are unknown.

## Trying the patch

With the patch beside an unpacked source tree, run

```sh
cd libjpeg-turbo-3.2.2
patch -p1 < ../libjpeg-turbo-3.2.2-rv32i.patch
```

Build without SIMD for RV32I and add `-DJPEG_RV32_SOFT_QUANT=1` or `-DJPEG_RV32_SOFT_QUANT=2` to the C flags. Mode 2 needs GNU-compatible inline assembly. The default is off. The guard checks for a 32-bit RISC-V compilation target, 8-bit samples, no `WITH_SIMD` and neither `__riscv_mul` nor `__riscv_zmmul`. It cannot detect physical hardware at runtime.

In this benchmark, the disabled patch gave the same raw firmware bytes as the unmodified build. The comparison rebuilds the two affected 8-bit modules and shares other objects. Source line numbers and debug information can change. The benchmark builds directly from source without CMake.

## Checks and measurements

With Lean 4.19.0 on the path, Python 3.9 or later and a C compiler, run

```sh
sh check.sh
```

Set `LEAN` or `CC` to choose another executable. No mathlib or downloads are needed with the tools installed. The script regenerates the arithmetic sequences in memory, checks them against the Lean file, builds the proofs and checks the axioms of the three final theorems. It also runs a separate C transcription. This covers 65,536 divisor arguments including zero and 16,385 magnitudes from 0 through 16,384 (1,073,807,360 pairs), then 5,406,716 boundary trials through 2³¹ − 1. The dense reference counts quotient steps. This test neither runs the patched encoder nor measures its speed.

For the following commands use a separate, **unmodified** 3.2.2 source tree. The first command compares checksums of the actual quantizer outputs for 65,536 accurate-mode table values and 64 signed inputs per value. The second needs cross tools and a simulator. [Reproduction details and all 42 recorded rows](results/README.md) include the Clang command.

```sh
sh bench/check_source.sh libjpeg-turbo-3.2.2
python3 bench/measure.py --source libjpeg-turbo-3.2.2 --core picorv32.v --build build/images images
```

## Other modes, tables and settings

Each counted run checked the output length and every byte against a native scalar build of the unmodified source. These are the recorded results. Apart from the two 119×96 runs, the following tests use the central 32×32 crop of `vgl_6434_0018a.bmp`. The grayscale input uses its green channel.

| Setting (32×32 crop unless stated) | Speedup of mode 2 | Cycles saved against mode 1 |
|---|---:|---:|
| Grayscale, 4:4:4, 4:2:2, 4:4:0, restart markers | 3.9× to 5.6× | 3.0 to 5.2 % |
| Optimized Huffman, arithmetic, progressive, arithmetic progressive | 2.8× to 4.4× | 1.9 to 3.7 % |
| Input smoothing | 3.1× | 2.0 % |
| Fast integer DCT | 5.1× | 1.6 % |
| Floating-point DCT | 1.0× | 0.0 % |
| Standard tables, quality 1 to 100 (8 settings) | 3.3× to 5.2× | 2.0 to 5.6 % |
| Quality 1, baseline limits disabled | 5.1× | 1.9 % |
| Nine custom cases including wrap and zero entries | 3.2× to 4.9× | 1.7 to 6.5 % |
| One memory wait cycle, 119×96 image | 4.7× | 4.4 % |
| Single-cycle barrel shifter, 119×96 image | 4.3× | 3.1 % |
| GCC `-O2` and `-O3` | 4.5× to 4.8× | 4.8 to 5.2 % |
| GCC `-Os` | 5.6× | 60.9 % |
| Clang 23.1.6 `-O3`, `-O2`, `-Os` | 5.5× to 5.7× | 63.8 to 64.7 % |

The floating-point DCT and quantizer are unchanged. That run took 15,200,996 cycles in the original and 15,201,117 in both patched modes. A 121-cycle difference disappears at the displayed precision.

In the accurate integer DCT, the 16-bit divisor argument is eight times the table entry modulo 65,536. For example, 8192 becomes zero and is treated as one, while 8193 becomes eight. The wrap test alternates 8191 and 8193. The zero test directly writes invalid entries to exercise compatibility. Matching bytes do not imply a valid JPEG for malformed tables.

## What Lean proves

| Arithmetic model | Theorem |
|---|---|
| The stock reciprocal gives ⌊(n + ⌊d/2⌋)/d⌋ for 1 ≤ d < 2¹⁶ and 0 ≤ n ≤ 2³¹ | `stock_exact` |
| Guarded division gives that quotient and the subtraction version terminates with it | `divide_exact`, `patched_exact` |
| For all 16-bit divisor arguments including zero, and all signed 32-bit coefficients except −2³¹, all three paths store the same low 16 bits and mode 2 terminates | `quantize_eq` |
| For the accurate integer table mapping, stock and mode 2 store the same low 16 bits. The general theorem also supplies mode 1 and termination | `quantize_eq_islow` |
| The modeled shift/add dispatch computes the product modulo 2³² | `dispatch_eq` |

There is no `sorry`, added axiom or `native_decide`. [The argument from the arithmetic to JPEG bytes](NOTE.md) relies on the target's C conversions, instruction semantics, DCT bounds and the rest of the encoder. These details and the timing results are outside Lean. The patch checker reads the arithmetic sequences and selected quantizer lines. It cannot establish equivalence of C programs.

## Measurement limits

The timer counts simulated clocks between two stores around `entry`, including call overhead, setup, compression, destruction and the output length store. Input loading, file I/O and the final comparison are outside the interval. The test uses a freestanding allocator and a memory destination. The results say nothing about frequency, energy or throughput on a real board. The patch is unsubmitted and has no upstream endorsement.

## Earlier work

- The [Independent JPEG Group's software](https://github.com/libjpeg-turbo/ijg/blob/bf8b31c1dcec2eac7583b86b3a4695d8efc5a7de/jcdctmgr.c) and the [12-bit path in libjpeg-turbo](https://github.com/libjpeg-turbo/libjpeg-turbo/blob/3.2.2/src/jcdctmgr.c) use guarded division. `FAST_DIVIDE` skips the guard. Mode 1 adapts the arithmetic to the 8-bit path with unsigned magnitudes and the original 16-bit divisor conversion.
- The reciprocal code cites Agner Fog's optimization manual and Robert Alverson's “Integer Division Using Reciprocals”. The proof here checks this implementation's arithmetic model.
- Small-quotient subtraction and replacing multiplication by shifts and additions are established techniques. The contribution here is their evaluation alongside the division baseline, a target-specific patch and the Lean proofs. We make no priority claim.

## Authorship and license

dIHlHIb is the author of this experiment. AI systems produced the patch, programs, proofs, review and text. **No human has reviewed this work.**

[LICENSE](LICENSE) covers the original material and explains the IJG terms for the patch. [README.ijg](README.ijg) supplies the upstream notice. This software is based in part on the work of the Independent JPEG Group.
