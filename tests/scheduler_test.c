/* cc -std=c11 -Wall -Wextra -Werror -Ikernel kernel/scheduler.c \
 *    tests/scheduler_test.c -o /tmp/scheduler-test && /tmp/scheduler-test */
#include "scheduler.h"
#include <assert.h>

static unsigned a_count, b_count;
static void a(void) { ++a_count; }
static void b(void) { ++b_count; }

static void periodic_trace(void)
{
    struct sched_job jobs[] = {
        {.step = a, .period = 2, .deadline = 1},
        {.step = b, .period = 4, .deadline = 3},
    };
    const int want[] = {0, 1, 0, -1, 0, 1, 0, -1};
    for (unsigned i = 0; i < sizeof want / sizeof *want; ++i)
        assert(sched_dispatch(jobs, 2, i) == want[i]);
    assert(a_count == 4 && b_count == 2);
}

static void ready_and_deadline(void)
{
    struct sched_job jobs[] = {
        {.step = a, .period = 20, .deadline = 1, .release = 12},
        {.step = b, .period = 20, .deadline = 2, .release = 10},
        {.step = b, .period = 20, .deadline = 6, .release = 5},
    };
    assert(sched_dispatch(jobs, 3, 10) == 2); /* Absolute 11 before 12. */
    assert(sched_dispatch(jobs, 3, 10) == 1);
    assert(sched_dispatch(jobs, 3, 11) == -1);
    assert(sched_dispatch(jobs, 3, 12) == 0);
}

static void late_and_tied(void)
{
    struct sched_job jobs[] = {
        {.step = a, .period = 4, .deadline = 2},
        {.step = b, .period = 4, .deadline = 2},
    };
    assert(sched_dispatch(jobs, 2, 15) == 0); /* Tie: table order. */
    assert(jobs[0].release == 16);            /* Skip stale activations. */
    assert(sched_dispatch(jobs, 2, 15) == 1);
    assert(sched_dispatch(jobs, 2, 15) == -1);
}

static void rollover(void)
{
    struct sched_job jobs[] = {
        {.step = a, .period = 5, .deadline = 3, .release = UINT32_MAX-1},
        {.step = b, .period = 5, .deadline = 1, .release = UINT32_MAX},
    };
    assert(sched_dispatch(jobs, 2, UINT32_MAX-2) == -1);
    assert(sched_dispatch(jobs, 2, UINT32_MAX) == 1); /* Absolute 0 before 1. */
    assert(sched_dispatch(jobs, 2, 0) == 0);
    assert(jobs[0].release == 3 && jobs[1].release == 4);
    assert(sched_dispatch(jobs, 2, 2) == -1);
    assert(sched_dispatch(jobs, 2, 3) == 0);
}

static void bad_slots(void)
{
    struct sched_job jobs[] = {
        {.step = a, .period = 0, .deadline = 1},
        {.step = 0, .period = 1, .deadline = 1},
        {.step = b, .period = 1, .deadline = 0},
        {.step = a, .period = UINT32_MAX, .deadline = 1},
        {.step = a, .period = 1, .deadline = UINT32_MAX},
    };
    assert(sched_dispatch(jobs, 5, 0) == -1);
    assert(sched_dispatch(0, 0, 0) == -1);
}

int main(void)
{
    periodic_trace();
    ready_and_deadline();
    late_and_tied();
    rollover();
    bad_slots();
    return 0;
}
