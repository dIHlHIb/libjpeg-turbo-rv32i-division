#ifndef BENCH_STDLIB_H
#define BENCH_STDLIB_H
#include <stddef.h>
#define EXIT_FAILURE 1
void *malloc(size_t);
void free(void *);
void exit(int);
char *getenv(const char *);
#endif
