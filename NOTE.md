# Why the integer paths should give the same bytes

This note gives the argument behind the patch. The statements marked **[Lean]** are proved in `lean/` for Lean 4.19.0 without mathlib. The rest is argued by hand or measured, as stated.

## Setting

In the 8-bit scalar RV32I build of libjpeg-turbo 3.2.2 without SIMD, `DCTELEM` is a 32-bit `int` and `UDCTELEM2` is 64 bits wide. For a table entry v the accurate integer mode passes d = 8v mod 2¹⁶ to `compute_reciprocal`. The function stores a reciprocal f, a correction c and a shift. `quantize` then computes, for a coefficient of magnitude n,

    ((n + c) mod 2³²) · f  >>  r

with a 32×32→64-bit product. RV32I has no multiply instruction. In the measured scalar integer configuration GCC 16.2 calls `__muldi3` for this product, once for each of the 64 coefficients of every block.

The patch stores an effective divisor d, replacing raw zero with one to reproduce the original identity path. It computes a = n + ⌊d/2⌋ and then

* mode 1: a / d, or 0 if a < d. This is the algorithm of the Independent JPEG Group’s software and of the 12-bit path in libjpeg-turbo.
* mode 2: 0 if a < d, repeated subtraction if a < 8d, and a / d otherwise. In addition, `MULTIPLY` in the accurate integer DCT uses fixed shift/add sequences.

## 1. The reciprocal is an exact division

**Theorem 1 [Lean, `stock_exact`].** Let 1 ≤ d < 2¹⁶ and 0 ≤ n ≤ 2³¹. The stock computation, in the word model, returns ⌊(n + ⌊d/2⌋) / d⌋.

*Proof.* d = 1 is a special case in the code with f = 1, c = 0 and total shift 0. For d ≥ 2 let b = ⌊log₂ d⌋, r = 32 + b, R = 2ʳ, m = n + ⌊d/2⌋ and write R = Fd + e with 0 ≤ e < d. Then m + 1 ≤ 2,147,516,416 < 2³² and 2ᵇ ≤ d < 2ᵇ⁺¹.

*e = 0.* Then d divides a power of two, so d = 2ᵇ and F = 2³². The code halves F and lowers the shift by one. The result is ⌊m·2³¹ / 2³¹⁺ᵇ⌋ = ⌊m/d⌋.

*0 < e ≤ d/2.* The code uses f = F and numerator m + 1. Put m = qd + s with 0 ≤ s < d. Multiplying by d,

    (m+1)·f·d = (m+1)R − (m+1)e.

Since e ≤ d/2 < 2ᵇ, we have 0 < (m+1)e ≤ 2³²·2ᵇ = R. Because (m+1)R = qdR + (s+1)R and 1 ≤ s+1 ≤ d, the right side is at least qdR and less than (q+1)dR. Hence ⌊(m+1)f / R⌋ = q.

*e > d/2.* The code uses f = F + 1 and numerator m. With e' = d − e ≤ d/2 < 2ᵇ,

    m·f·d = mR + m·e',   0 ≤ m·e' < 2³²·2ᵇ = R.

Because mR = qdR + sR and s+1 ≤ d, this is again in [qdR, (q+1)dR).

*No word overflows.* In the last two cases d ≥ 2ᵇ + 1, hence 2³²d ≥ R + 2³². Even when rounding up, fd = R + (d − e) < R + 2³², so f < 2³². Both factors are below 2³², so the product is below 2⁶⁴. The quotient is at most m < 2³². ∎

## 2. The replacement computes the same number

**Theorem 2 [Lean, `divide_exact`, `patched_exact`].** For the same d and n, modes 1 and 2 return ⌊(n + ⌊d/2⌋) / d⌋, and mode 2 terminates. When d ≤ a < 8d, one subtraction precedes the loop, leaving less than 7d. At most six more subtractions and a final failed test suffice. The model supplies fuel for eight tests and proves a result of `some`, excluding exhaustion. The comparison bound 8d ≤ 524,280 is below 2¹⁹.

**Theorem 3 [Lean, `quantize_eq`].** For every 16-bit argument d of `compute_reciprocal`, including 0, and every 32-bit coefficient t ≠ −2³¹, the three models give the same 16-bit result.

For the accurate table mapping, `quantize_eq_islow` states the stock-to-mode-2 equality. Apply `quantize_eq` with d = (8v) mod 2¹⁶ to obtain the mode 1 equality and termination as well. A raw zero maps to divisor one. The signed theorem excludes −2³¹ because negating that value in the original C would overflow.

## 3. From word arithmetic to the DCT

**Theorem 4 [Lean, `dispatch_eq`].** For every 32-bit word x and integer c, the modeled dispatch returns the low 32 bits of x·c. Each of the twelve positive-magnitude chains has six to nine shift, add or subtract operations. Five cases also negate the result. The fallback is unsigned multiplication.

The following steps are by inspection. Assume the ordinary RV32 ILP32 build, 8-bit bytes, 16-bit `short`, 32-bit `int` and `long`, 64-bit `unsigned long long`, low-bit two's-complement conversions and the usual signed right shift. Use the standard scalar settings, including the default full-width `MULTIPLY16C16`. In the RV instructions each output is a single register, each shift is an immediate below 32, and additions, subtractions and left shifts keep the low 32 bits. A destination can coincide with an input. The unsigned negations also wrap. The conversion back to `JLONG` recovers the signed value when the original signed multiplication is in range.

**Accurate integer DCT.** Let B bound the absolute values entering one one-dimensional pass. Each input pair sum or difference is bounded by 2B. Expand the eight outputs in `jfdctint.c` before descaling, writing even the unmultiplied outputs on the scale 8192. In order 0 through 7, the sums of absolute weights on the eight inputs are

    65536, 59386, 60544, 59380, 65536, 59386, 60548, 59384.

For example, output 7 has weights −11363, 9633, −6436 and 2260 on four pair differences, giving 2·29692. The first pass thus takes B = 128 to at most 4096 after dividing by 2¹¹. The second takes B = 4096 to at most 8192 after dividing by 2¹⁵. The rounding does not increase these integer bounds. For an intermediate in the odd part, bounding each term separately gives at most

    (2·25172 + 4·20995 + 4·16069 + 8·9633) B = 275664 B.

The even part is smaller. Even with the largest rounding offset the bound is 1,129,136,128, below 2³¹. This checks the original signed products and sums, which the modular theorem alone cannot do.

**Fast integer DCT.** The blanket ±8K comment in `jdct.h` is unsafe here. A block with value 255 in the upper left and lower right 4×4 quadrants and zero elsewhere gives 12,869 at position (1,1) after centering and the default fast transform. In `jfdctfst.c`, pair sums and differences are bounded by 2B, their next sums by 4B, and the arguments to constant multiplication by 8B. With constants 98, 139, 181 and 334 on scale 256, the odd part has |z5| ≤ 4B, |z2| ≤ 7B, |z4| ≤ 10B, |z3| ≤ 3B and |z11|, |z13| ≤ 5B, allowing for shifts. The even outputs are at most 10B. Thus 15B bounds a pass and 15²·128 = 28,800 bounds both passes. Even 8·1920·334 + 128 fits a signed word. Neither transform reaches −2³¹.

## 4. From coefficients to a file

The stock code recovers the reciprocal's bits from signed table storage by unsigned conversion. The total shift is zero for divisor arguments 0 and 1 (the stored shift is −32), and otherwise lies between 32 and 47. The patched magnitude uses unsigned subtraction. On the allowed signed inputs the quotient is no larger than the magnitude, so restoring its sign fits in `int`. Keeping the low 16 bits matches the target conversion to `JCOEF`.

The patch keeps the table allocation and the `UINT16` argument. The accurate transform passes 8v modulo 65,536. The fast transform uses a different scale for each position and then the same 16-bit conversion. Its largest possible pre-shift product plus rounding is 65535·31521 + 1024 = 2,065,729,759. The general theorem covers either resulting argument. The return flag from `compute_reciprocal` is unused without SIMD. Only the first plane of the private table is needed by the new quantizer. The floating-point path uses separate routines.

For successful deterministic encodes with the same inputs and settings, equal quantized blocks feed the same later stages. This is the reason to expect equal bytes. It assumes correct compilation and execution and defined behavior in the remaining encoder. It gives no guarantee that malformed inputs can be encoded. The tests compare compiled outputs for particular cases. Lean covers neither the compiler nor entire files.

## 5. Interpreting the counts

On the bird image, switching from a reciprocal to guarded division saved 77,704,964 of the 78,934,027 cycles saved overall. This comparison includes changes in table setup, arithmetic and generated code. It does not time a single instruction or separate the two mode 2 changes. On PicoRV32 the default shifter is iterative, so the chains double by adding a register to itself. Whether explicit chains help depends on how the compiler expands constant products.
