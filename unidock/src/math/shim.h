/* Included before every file of musl/, so that those files stay exactly as musl ships them.

   Added by the AMDockVS developers, 2026. See "About this fork" in README.md. */
#ifndef UNIDOCK_MATH_SHIM_H
#define UNIDOCK_MATH_SHIM_H

#include <endian.h>
#include <float.h>
#include <math.h>
#include <stdint.h>

/* musl's own features.h defines it; the system's does not. */
#define hidden __attribute__((__visibility__("hidden")))

/* glibc's math.h declares these names with other types. */
#undef issignaling
#undef __signgam
#define __sin unidock_musl_sin
#define __cos unidock_musl_cos
#define __tan unidock_musl_tan
#define __sinl unidock_musl_sinl
#define __cosl unidock_musl_cosl
#define __tanl unidock_musl_tanl
#define __polevll unidock_musl_polevll
#define __p1evll unidock_musl_p1evll
#define __sindf unidock_musl_sindf
#define __cosdf unidock_musl_cosdf
#define __tandf unidock_musl_tandf
#define __rem_pio2f unidock_musl_rem_pio2f
#define __rem_pio2_large unidock_musl_rem_pio2_large
#define __expo2 unidock_musl_expo2
#define __expo2f unidock_musl_expo2f

#endif
