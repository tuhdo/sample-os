#ifndef SAMPLE_OS_BIOS_H
#define SAMPLE_OS_BIOS_H

#include <stdint.h>

/* Legacy PC BIOS only. Call on the boot CPU in flat, non-paged, ring-0
 * protected mode with interrupts disabled. Keep the BIOS IVT and its
 * PIC/PIT/keyboard configuration intact. See docs/bios-bridge.md. */
void bios_putchar(char ch);     /* page 0; newline is caller-supplied CR, LF */
int bios_poll_key(void);        /* -1 if empty; otherwise BIOS scan:ASCII */
uint32_t bios_ticks(void);      /* BIOS ticks since midnight, not monotonic */
void bios_idle(void);           /* sleep until the next legacy hardware IRQ */

#endif
