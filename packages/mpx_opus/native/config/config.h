/* How libopus is built: float, plain C, 48 kHz, no neural extensions. The same
 * for every target, so a file does not depend on where it was made more than
 * the compiler's floating point does. */
#ifndef MPX_OPUS_CONFIG_H
#define MPX_OPUS_CONFIG_H

#define OPUS_BUILD 1
/* Nothing of the libraries is exported: only what mpx_opus.h names. */
#define OPUS_EXPORT
#define PACKAGE_VERSION "1.6.1"

/* Logarithms and powers by the library's own approximation, not libm's. */
#define FLOAT_APPROX 1
/* Checks on what a damaged packet could do. */
#define ENABLE_HARDENING 1

#ifdef _MSC_VER
#define USE_ALLOCA 1
#else
#define VAR_ARRAYS 1
#define HAVE_LRINT 1
#define HAVE_LRINTF 1
#define OP_HAVE_LRINTF 1
#endif

#endif
