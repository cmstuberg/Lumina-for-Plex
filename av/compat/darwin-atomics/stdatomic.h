/*
 * C11 <stdatomic.h> for ffmpeg on 32-bit PowerPC Mac OS X with Apple gcc-4.0
 * (C99, no __sync builtins), built on libkern's OSAtomic (Mac OS X 10.4+).
 *
 * ffmpeg's own fallback (compat/atomics/pthread) takes ONE global mutex for every
 * atomic load, store and add. Frame-threaded video decoding does that constantly, so
 * decoder threads queue on the lock: on the quad, 4 threads decoded slower than 2.
 * This header keeps the same interface (every atomic type is intptr_t, 32 bits here)
 * but uses lock-free OSAtomic operations and memory barriers instead.
 *
 * Used only by av/build.sh PROFILE=video (Lumina); the audio build keeps ffmpeg's own.
 */
#ifndef PPC_DARWIN_STDATOMIC_H
#define PPC_DARWIN_STDATOMIC_H

#include <stdint.h>

/* libkern/OSAtomic.h itself would pull in <stdbool.h>, whose `bool` macro breaks
   AltiVec's `vector bool` in ffmpeg's ppc code, so declare the three calls we use
   (libSystem, Mac OS X 10.4+; the 10.4 SDK's prototypes take plain int32_t *). */
extern _Bool OSAtomicCompareAndSwap32Barrier(int32_t oldValue, int32_t newValue, int32_t *theValue);
extern int32_t OSAtomicAdd32Barrier(int32_t theAmount, int32_t *theValue);
extern void OSMemoryBarrier(void);

#define ATOMIC_FLAG_INIT 0
#define ATOMIC_VAR_INIT(value) (value)
#define atomic_init(obj, value) do { *(obj) = (value); } while (0)
#define kill_dependency(y) ((void)0)
#define atomic_signal_fence(order) ((void)0)
#define atomic_is_lock_free(obj) 1

typedef intptr_t atomic_flag;
typedef intptr_t atomic_bool;
typedef intptr_t atomic_char;
typedef intptr_t atomic_schar;
typedef intptr_t atomic_uchar;
typedef intptr_t atomic_short;
typedef intptr_t atomic_ushort;
typedef intptr_t atomic_int;
typedef intptr_t atomic_uint;
typedef intptr_t atomic_long;
typedef intptr_t atomic_ulong;
typedef intptr_t atomic_llong;
typedef intptr_t atomic_ullong;
typedef intptr_t atomic_wchar_t;
typedef intptr_t atomic_int_least8_t;
typedef intptr_t atomic_uint_least8_t;
typedef intptr_t atomic_int_least16_t;
typedef intptr_t atomic_uint_least16_t;
typedef intptr_t atomic_int_least32_t;
typedef intptr_t atomic_uint_least32_t;
typedef intptr_t atomic_int_least64_t;
typedef intptr_t atomic_uint_least64_t;
typedef intptr_t atomic_int_fast8_t;
typedef intptr_t atomic_uint_fast8_t;
typedef intptr_t atomic_int_fast16_t;
typedef intptr_t atomic_uint_fast16_t;
typedef intptr_t atomic_int_fast32_t;
typedef intptr_t atomic_uint_fast32_t;
typedef intptr_t atomic_int_fast64_t;
typedef intptr_t atomic_uint_fast64_t;
typedef intptr_t atomic_intptr_t;
typedef intptr_t atomic_uintptr_t;
typedef intptr_t atomic_size_t;
typedef intptr_t atomic_ptrdiff_t;
typedef intptr_t atomic_intmax_t;
typedef intptr_t atomic_uintmax_t;

/* intptr_t is 32 bits on ppc/ppc7400/ppc970 (32-bit) */
typedef char ppc_atomic_intptr_is_32_bits[sizeof(intptr_t) == 4 ? 1 : -1];

static inline void atomic_thread_fence(int order)
{
    (void)order;
    OSMemoryBarrier();
}

static inline void atomic_store(intptr_t *object, intptr_t desired)
{
    OSMemoryBarrier();                  /* release: earlier writes first */
    *(volatile intptr_t *)object = desired;
    OSMemoryBarrier();                  /* and seq_cst with later loads */
}
#define atomic_store_explicit(object, desired, order) atomic_store(object, desired)

static inline intptr_t atomic_load(intptr_t *object)
{
    intptr_t v = *(volatile intptr_t *)object;
    OSMemoryBarrier();                  /* acquire: later reads after this one */
    return v;
}
#define atomic_load_explicit(object, order) atomic_load(object)

static inline int atomic_compare_exchange_strong(intptr_t *object, intptr_t *expected, intptr_t desired)
{
    for (;;) {
        intptr_t cur;
        if (OSAtomicCompareAndSwap32Barrier((int32_t)*expected, (int32_t)desired, (int32_t *)object))
            return 1;
        cur = *(volatile intptr_t *)object;
        if (cur != *expected) {
            *expected = cur;            /* failed because the value differs: report it */
            return 0;
        }
        /* lost a reservation without the value changing: try again (strong CAS) */
    }
}
#define atomic_compare_exchange_strong_explicit(object, expected, desired, success, failure) \
    atomic_compare_exchange_strong(object, expected, desired)
#define atomic_compare_exchange_weak(object, expected, desired) \
    atomic_compare_exchange_strong(object, expected, desired)
#define atomic_compare_exchange_weak_explicit(object, expected, desired, success, failure) \
    atomic_compare_exchange_strong(object, expected, desired)

static inline intptr_t atomic_exchange(intptr_t *object, intptr_t desired)
{
    intptr_t old;
    do {
        old = *(volatile intptr_t *)object;
    } while (!OSAtomicCompareAndSwap32Barrier((int32_t)old, (int32_t)desired, (int32_t *)object));
    return old;
}
#define atomic_exchange_explicit(object, desired, order) atomic_exchange(object, desired)

static inline intptr_t atomic_fetch_add(intptr_t *object, intptr_t operand)
{
    return (intptr_t)OSAtomicAdd32Barrier((int32_t)operand, (int32_t *)object) - operand;
}
static inline intptr_t atomic_fetch_sub(intptr_t *object, intptr_t operand)
{
    return (intptr_t)OSAtomicAdd32Barrier(-(int32_t)operand, (int32_t *)object) + operand;
}

/* or/xor/and: OSAtomic's versions that return the old value are 10.5+, so use CAS */
#define PPC_FETCH_MODIFY(opname, op)                                                   \
static inline intptr_t atomic_fetch_ ## opname(intptr_t *object, intptr_t operand)     \
{                                                                                      \
    intptr_t old;                                                                      \
    do {                                                                               \
        old = *(volatile intptr_t *)object;                                            \
    } while (!OSAtomicCompareAndSwap32Barrier((int32_t)old, (int32_t)(old op operand), \
                                              (int32_t *)object));            \
    return old;                                                                        \
}
PPC_FETCH_MODIFY(or,  |)
PPC_FETCH_MODIFY(xor, ^)
PPC_FETCH_MODIFY(and, &)
#undef PPC_FETCH_MODIFY

#define atomic_fetch_add_explicit(object, operand, order) atomic_fetch_add(object, operand)
#define atomic_fetch_sub_explicit(object, operand, order) atomic_fetch_sub(object, operand)
#define atomic_fetch_or_explicit(object, operand, order)  atomic_fetch_or(object, operand)
#define atomic_fetch_xor_explicit(object, operand, order) atomic_fetch_xor(object, operand)
#define atomic_fetch_and_explicit(object, operand, order) atomic_fetch_and(object, operand)

#define atomic_flag_test_and_set(object) atomic_exchange(object, 1)
#define atomic_flag_test_and_set_explicit(object, order) atomic_flag_test_and_set(object)
#define atomic_flag_clear(object) atomic_store(object, 0)
#define atomic_flag_clear_explicit(object, order) atomic_flag_clear(object)

/* ffmpeg still builds compat/atomics/pthread/stdatomic.c (it defines these); unused here */
void avpriv_atomic_lock(void);
void avpriv_atomic_unlock(void);

#endif /* PPC_DARWIN_STDATOMIC_H */
