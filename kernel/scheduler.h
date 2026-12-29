#ifndef SAMPLE_OS_SCHEDULER_H
#define SAMPLE_OS_SCHEDULER_H

#include <stdint.h>

/* One periodic kernel job. step() runs to completion on the caller's stack:
 * poll rather than block. Times use the caller's 32-bit tick counter.
 * Period and relative deadline must each be in [1, INT32_MAX].
 * Set release to the first activation tick (zero when omitted). */
struct sched_job {
    void (*step)(void);
    uint32_t period;
    uint32_t deadline;
    uint32_t release;
};

/* Run at most one ready job; return its index or -1 if none is ready.
 * The caller owns the table (initialize once) and advances now monotonically
 * modulo 2^32. Each release must lie within half a counter cycle of now.
 * Call only from the dispatch loop, never from an interrupt or a callback. */
int sched_dispatch(struct sched_job *jobs, int count, uint32_t now);

#endif
