OUTPUT_FORMAT(elf32-i386)
ENTRY(_start)
SECTIONS
{
    . = 0x2000;
    .text : { KEEP(*(.entry)) *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    /* Includes the firmware-call stack and all 16-bit entry points. */
    .bios ALIGN(16) : { KEEP(*(.bios)) }
    ASSERT(_start == 0x2000, "boot loader expects _start at 0x2000")
    ASSERT(SIZEOF(.bios) > 0, "BIOS trampoline is missing")
    ASSERT(. <= 0x7000, "kernel overlaps the boot sector or boot stack")
    .bss 0x20000 (NOLOAD) : {
        __bss_start = .;
        *(.bss .bss.* COMMON)
        __bss_end = .;
        . = ALIGN(16);
        . += 0x4000;
        __stack_top = .;
    }
    ASSERT(__stack_top < 0x80000, "protected-mode stack exceeds conventional RAM budget")
    /DISCARD/ : { *(.note*) *(.comment*) *(.eh_frame*) }
}
