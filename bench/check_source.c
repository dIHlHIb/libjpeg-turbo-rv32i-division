/*
 * Runs the static functions of the real jcdctmgr.c, as patched and as shipped,
 * on this machine. check_source.sh compiles it three times and compares the output:
 *   for the patched modes with -DJPEG_RV32_SOFT_QUANT=n -D__riscv -D__riscv_xlen=32.
 * All 65536 values of a quantization table entry, 64 coefficients each.
 */
#define BITS_IN_JSAMPLE 8
#include "jcdctmgr.c"

/* The transforms are not used here. */
void jpeg_fdct_islow(DCTELEM *data) { (void)data; }
void jpeg_fdct_ifast(DCTELEM *data) { (void)data; }
void jpeg_fdct_float(FAST_FLOAT *data) { (void)data; }

int main(void)
{
  static const int around[] = { 0, 1, 2, 3, 4, 7, 8, 9, 15, 16, 100, 1000 };
  DCTELEM table[4 * 64], work[64];
  JCOEF out[64];
  unsigned v;
  unsigned long long hash = 1469598103934665603ULL;
  int i, k;

  for (v = 0; v < 65536; v++) {
    int d = (UINT16)(v << 3);
    unsigned seed = v * 2654435761U + 1;
    for (i = 0; i < 64; i++)
      compute_reciprocal((UINT16)(v << 3), &table[i]);
    for (i = 0; i < 64; i++) {
      if (i < 48) {             /* quotient steps */
        long long t = (long long)around[i % 12] * d + d / 2 + (i / 12) % 2 - 1;
        if (t > 16383) t = 16383;
        work[i] = (DCTELEM)(i < 24 ? t : -t);
      } else {
        seed = seed * 1664525U + 1013904223U;
        work[i] = (DCTELEM)(seed >> 17) - 16384;
      }
    }
    quantize(out, table, work);
    for (k = 0; k < 64; k++)
      hash = (hash ^ (unsigned short)out[k]) * 1099511628211ULL;
  }
  printf("%016llx\n", hash);
  return 0;
}
