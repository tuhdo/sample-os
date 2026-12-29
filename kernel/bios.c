#include "bios.h"

/* These labels are 16-bit code, not C functions. Only bios_run16 may
 * invoke them. All addresses must fit in segment 0. */
extern const char bios_rm_putchar[], bios_rm_key[], bios_rm_ticks[], bios_rm_idle[];
extern uint32_t bios_run16(const char *routine, uint32_t argument);

void bios_putchar(char ch)
{
    bios_run16(bios_rm_putchar, (unsigned char)ch);
}

int bios_poll_key(void)
{
    return (int)bios_run16(bios_rm_key, 0);
}

uint32_t bios_ticks(void)
{
    return bios_run16(bios_rm_ticks, 0);
}

void bios_idle(void)
{
    bios_run16(bios_rm_idle, 0);
}
