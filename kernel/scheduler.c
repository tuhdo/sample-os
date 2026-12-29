#include "scheduler.h"

int sched_dispatch(struct sched_job *jobs, int count, uint32_t now)
{
    int best = -1;
    int32_t best_time_left = 0;

    for (int i = 0; i < count; ++i) {
        const struct sched_job *job = &jobs[i];
        uint32_t age = now - job->release;
        if (!job->step || !job->period || job->period > INT32_MAX ||
            !job->deadline || job->deadline > INT32_MAX || age > INT32_MAX)
            continue;

        /* Earliest absolute deadline wins. Subtracting now from every
         * candidate preserves that ordering across the clock's rollover.
         * Negative means overdue; equal deadlines keep the first slot. */
        int32_t time_left = (int32_t)job->deadline - (int32_t)age;
        if (best < 0 || time_left < best_time_left) {
            best = i;
            best_time_left = time_left;
        }
    }

    if (best >= 0) {
        struct sched_job *job = &jobs[best];
        /* Run a late poll once, not once per missed period. Stay on its
         * original phase, even when the foreground is slow to return. */
        uint32_t elapsed = now - job->release;
        job->release = now + job->period - elapsed % job->period;
        job->step();
    }
    return best;
}
