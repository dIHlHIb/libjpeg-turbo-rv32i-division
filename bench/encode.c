/*
 * One JPEG compression, described by a block of 32-bit words.
 * With HOST defined this is a normal program (job file in, JPEG file out).
 * Otherwise it runs on the simulated core, with the job at 0x80000, the
 * output at 0xe0000 and a 512 KiB heap at 0x100000.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "jpeglib.h"

struct job {
  unsigned bytes;               /* of everything after this word */
  unsigned width, height, components, quality;
  unsigned h_samp, v_samp, progressive, optimize, arithmetic, dct;
  unsigned restart_rows, smoothing;
  unsigned tables;              /* 0 standard, 1 custom, 2 custom, written raw */
  unsigned force_baseline;
  unsigned table[2][64];
  unsigned char pixels[];
};

#define OUT_MAX 131064

static void silent(j_common_ptr c) { (void)c; }
static void emit(j_common_ptr c, int level) { (void)c; (void)level; }
static unsigned char *out_start;
static unsigned out_bytes;
static void fail(j_common_ptr c);
static void init_dest(j_compress_ptr c)
{
  c->dest->next_output_byte = out_start;
  c->dest->free_in_buffer = OUT_MAX;
}
static boolean overflow(j_compress_ptr c) { fail((j_common_ptr)c); return FALSE; }
static void finish_dest(j_compress_ptr c)
{
  out_bytes = OUT_MAX - (unsigned)c->dest->free_in_buffer;
}

static void compress(struct job *j)
{
  struct jpeg_compress_struct c;
  struct jpeg_error_mgr err;
  struct jpeg_destination_mgr dest;
  unsigned char *row = j->pixels;
  int i, k;

  memset(&c, 0, sizeof(c));
  memset(&err, 0, sizeof(err));
  memset(&dest, 0, sizeof(dest));
  err.error_exit = fail;
  err.emit_message = emit;
  err.reset_error_mgr = silent;
  c.err = &err;
  jpeg_create_compress(&c);
  dest.init_destination = init_dest;
  dest.empty_output_buffer = overflow;
  dest.term_destination = finish_dest;
  c.dest = &dest;
  c.image_width = j->width;
  c.image_height = j->height;
  c.input_components = (int)j->components;
  c.in_color_space = j->components == 1 ? JCS_GRAYSCALE : JCS_RGB;
  jpeg_set_defaults(&c);
  jpeg_set_quality(&c, (int)j->quality, (boolean)j->force_baseline);
  if (j->tables)
    for (i = 0; i < 2; i++) {
      jpeg_add_quant_table(&c, i, j->table[i], 100, (boolean)j->force_baseline);
      if (j->tables == 2)
        for (k = 0; k < 64; k++)
          c.quant_tbl_ptrs[i]->quantval[k] = (UINT16)j->table[i][k];
    }
  c.comp_info[0].h_samp_factor = (int)j->h_samp;
  c.comp_info[0].v_samp_factor = (int)j->v_samp;
  c.dct_method = (J_DCT_METHOD)j->dct;
  c.optimize_coding = (boolean)j->optimize;
  c.arith_code = (boolean)j->arithmetic;
  c.restart_in_rows = (int)j->restart_rows;
  c.smoothing_factor = (int)j->smoothing;
  if (j->progressive)
    jpeg_simple_progression(&c);
  jpeg_start_compress(&c, TRUE);
  while (c.next_scanline < c.image_height) {
    JSAMPROW r = row;
    jpeg_write_scanlines(&c, &r, 1);
    row += j->width * j->components;
  }
  jpeg_finish_compress(&c);
  jpeg_destroy_compress(&c);
}

#ifdef HOST

static void fail(j_common_ptr c)
{
  fprintf(stderr, "libjpeg error %d\n", c->err->msg_code);
  exit(1);
}

int main(int argc, char **argv)
{
  static union { struct job j; unsigned char raw[0x60000]; } in;
  static unsigned char out[OUT_MAX];
  FILE *f;

  if (argc != 3 || !(f = fopen(argv[1], "rb"))) return 2;
  if (fread(in.raw, 1, sizeof(in.raw), f) < sizeof(struct job)) return 2;
  fclose(f);
  out_start = out;
  compress(&in.j);
  if (!(f = fopen(argv[2], "wb"))) return 2;
  fwrite(out, 1, out_bytes, f);
  return fclose(f);
}

#else

static unsigned char *next = (unsigned char *)0x100000;

void *malloc(size_t n)
{
  unsigned char *p = next;
  next += (n + 15u) & ~15u;
  return next <= (unsigned char *)0x180000 ? p : 0;
}
void free(void *p) { (void)p; }
void *memcpy(void *d, const void *s, size_t n)
{
  unsigned char *p = d; const unsigned char *q = s;
  while (n--) *p++ = *q++;
  return d;
}
void *memset(void *d, int c, size_t n)
{
  unsigned char *p = d;
  while (n--) *p++ = (unsigned char)c;
  return d;
}
int memcmp(const void *a, const void *b, size_t n)
{
  const unsigned char *p = a, *q = b;
  for (; n--; p++, q++)
    if (*p != *q) return (int)*p - (int)*q;
  return 0;
}

static void fail(j_common_ptr c)
{
  *(volatile unsigned *)0x200004 = 1 + (unsigned)c->err->msg_code;
  for (;;) {}
}

int entry(void)
{
  out_start = (unsigned char *)0xe0004;
  compress((struct job *)0x80000);
  *(volatile unsigned *)0xe0000 = out_bytes;
  return 0;
}

#endif
