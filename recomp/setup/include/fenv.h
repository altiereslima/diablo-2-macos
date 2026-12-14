/* See string.h in this folder. macOS's rounding modes (the SDK's values), for the recompiled game code. */
#ifndef SETUP_FENV_H
#define SETUP_FENV_H
#if defined(__x86_64__)
#define FE_TONEAREST  0x0000
#define FE_DOWNWARD   0x0400
#define FE_UPWARD     0x0800
#define FE_TOWARDZERO 0x0C00
#else
#define FE_TONEAREST  0x00000000
#define FE_UPWARD     0x00400000
#define FE_DOWNWARD   0x00800000
#define FE_TOWARDZERO 0x00C00000
#endif
int fesetround(int);
int fegetround(void);
#endif
