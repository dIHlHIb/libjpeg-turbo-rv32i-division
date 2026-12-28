/* Just enough of <stdio.h> to compile the JPEG encoder without a C library. */
#ifndef BENCH_STDIO_H
#define BENCH_STDIO_H
#include <stddef.h>
typedef struct bench_file FILE;
extern FILE *stderr;
int fprintf(FILE *, const char *, ...);
int snprintf(char *, size_t, const char *, ...);
int sscanf(const char *, const char *, ...);
int fflush(FILE *);
int ferror(FILE *);
size_t fread(void *, size_t, size_t, FILE *);
size_t fwrite(const void *, size_t, size_t, FILE *);
#endif
