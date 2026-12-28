/*
 * Compare unsigned magnitudes 0..16384 for every 16-bit divisor argument.
 * The dense reference counts steps. The sparse reference uses division.
 * No signed coefficient or transform is executed here.
 * Also checks boundary values up to 2^31 - 1, and divisor 0.
 *
 * This is a transcription. bench/check_source.c runs the real source files.
 */
#include <stdint.h>
#include <stdio.h>

static uint32_t recip, corr;
static int total;

static void table(uint32_t d)
{
  int b = 0;
  uint64_t fq, fr;
  if (d <= 1) { recip = 1; corr = 0; total = 0; return; }
  while (d >> (b + 1)) b++;
  total = 32 + b;
  fq = ((uint64_t)1 << total) / d;
  fr = ((uint64_t)1 << total) % d;
  corr = d / 2;
  if (fr == 0) { fq >>= 1; total--; }
  else if (fr <= d / 2) corr++;
  else fq++;
  recip = (uint32_t)fq;
}

static uint32_t stock(uint32_t n)
{
  return (uint32_t)(((uint64_t)(uint32_t)(n + corr) * recip) >> total);
}

static uint32_t patched(uint32_t n, uint32_t d)
{
  uint32_t q;
  n += d >> 1;
  if (n < d) return 0;
  if (n < 8 * d) {
    q = 1; n -= d;
    while (n >= d) { q++; n -= d; }
    return q;
  }
  return n / d;
}

/* Signs only negate the result, so one magnitude covers both of them. */
int main(void)
{
  uint64_t dense = 0, sparse = 0;
  uint32_t d, n, q, r;
  int k;

  for (d = 0; d < 65536; d++) {
    uint32_t e = d ? d : 1;
    table(d);
    /* q and r follow (n + e/2) / e by counting, without any division */
    q = 0; r = e / 2;
    if (e == 1) r = 0;
    for (n = 0; n <= 16384; n++) {
      if (stock(n) != q || patched(n, e) != q) {
        printf("mismatch: divisor %u, magnitude %u\n", (unsigned)d, (unsigned)n);
        return 1;
      }
      dense++;
      if (++r == e) { r = 0; q++; }
    }
    for (k = 15; k <= 31; k++) {
      uint32_t top = (uint32_t)(((uint64_t)1 << k) - 1) / e;
      int64_t base = (int64_t)top * e - e / 2;
      int s;
      for (s = -2; s <= 2; s++) {
        int64_t v = base + s;
        if (v < 0 || v > 0x7fffffff) continue;
        n = (uint32_t)v;
        q = (uint32_t)(((uint64_t)n + e / 2) / e);
        if (stock(n) != q || patched(n, e) != q) {
          printf("mismatch: divisor %u, magnitude %u\n", (unsigned)d, (unsigned)n);
          return 1;
        }
        sparse++;
      }
    }
  }
  printf("Quantizer: %llu divisor/magnitude pairs and %llu boundary pairs agree.\n",
         (unsigned long long)dense, (unsigned long long)sparse);
  return 0;
}
