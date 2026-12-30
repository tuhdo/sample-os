#ifndef SAMPLE_OS_SHELL_H
#define SAMPLE_OS_SHELL_H

void shell_init(void);
void shell_step(void);             /* Poll at most one BIOS keystroke. */
void shell_background_step(void);  /* Advance a pending demo by one step. */

#endif
