#include "bios.h"
#include "scheduler.h"
#include "shell.h"

void shell_main(void)
{
    struct sched_job jobs[] = {
        { .step = shell_step,            .period = 2, .deadline = 1 },
        { .step = shell_background_step, .period = 4, .deadline = 3 }
    };
    unsigned tick = 0;
    shell_init();
    for (;;) {
        /* Two keyboard polls and one background step per four logical turns.
           Sleep in firmware until IRQ0 or a key, not in protected mode. */
        for (unsigned turn = 0; turn < 4; ++turn)
            sched_dispatch(jobs, sizeof jobs / sizeof jobs[0], tick++);
        bios_idle();
    }
}
