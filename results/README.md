# Reproducing the recorded measurements

[cycles.jsonl](cycles.jsonl) contains 42 cases and three cycle counts per case. The original experiment identified libjpeg-turbo 3.2.2 at `1c00544ba99e`, [PicoRV32](https://github.com/YosysHQ/picorv32/blob/ef203c2b0a3fb793280f5114941416c425c5b461/picorv32.v) at `ef203c2b0a3fb793280f5114941416c425c5b461`, GCC 16.2.0 with RV32I libgcc, GNU binutils 2.47, Clang 23.1.6 and Verilator 5.054. These are historical measurements. The JSON includes compiler version labels. The script itself prints `gcc` or `other`. Record the actual compiler versions separately.

Run from the package root with Python 3.9 or later, a little-endian 64-bit host with 32-bit C `unsigned`, `cc`, `patch`, a C++ build environment for Verilator, the cross tools and the two upstream inputs. Use a fresh build directory and a new output file for each invocation. The output option appends. Adjust `--cross` if the tool prefix differs. Clang also needs the target headers. GCC still assembles the startup code and links with libgcc.

```sh
python3 bench/measure.py --source libjpeg-turbo-3.2.2 --core picorv32.v \
  --build build/gcc --out build/gcc.jsonl modes tables wait barrel images options edge
python3 bench/measure.py --source libjpeg-turbo-3.2.2 --core picorv32.v \
  --build build/clang --out build/clang.jsonl \
  --compiler "clang --target=riscv32-unknown-elf" options
```

The RV32I core has no multiplier or divider. The default shifter is iterative. `barrel=1` selects the barrel shifter and `wait=1` inserts one wait cycle per memory transfer. Timings include one entire call to the benchmark entry point. The three variants use the same settings for each row.

- `stock` sets the patch switch to zero. The benchmark requires its raw image to match the unmodified build. It rebuilds `jcdctmgr-8.c` and `jfdctint-8.c` for each variant and shares all other objects.
- `divide` selects guarded division. `combined` adds small-quotient subtraction and explicit constant products.
- `stock_over_combined` is stock cycles divided by combined cycles. `percent_below_divide` is 100 times the difference between divide and combined cycles divided by divide cycles. Compute summaries directly from the integers.
- The simulator requires the output length and bytes to equal those from the native unmodified encoder before reporting cycles. The file records lengths and counts. The images, firmware and JPEG files are absent.

[check.txt](check.txt) is the original transcript of the proof, arithmetic and native source checks. The native check compares one rolling checksum per variant over 4,194,304 coefficients. Neither command measures speed.
