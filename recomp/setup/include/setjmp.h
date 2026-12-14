/* See string.h in this folder. macOS's jmp_buf: 48 ints on arm64, 37 ints on x86_64 (the SDK's _JBLEN). */
#ifndef SETUP_SETJMP_H
#define SETUP_SETJMP_H
#if defined(__x86_64__)
typedef int jmp_buf[37];
#else
typedef int jmp_buf[48];
#endif
int setjmp(jmp_buf) __attribute__((returns_twice));
void longjmp(jmp_buf, int) __attribute__((noreturn));
int _setjmp(jmp_buf) __attribute__((returns_twice));
void _longjmp(jmp_buf, int) __attribute__((noreturn));
#endif
