ENTRY(_start)
SECTIONS {
    . = 0x2000;
    .entry : { *(.entry) }
    .bios  : { *(.bios) }
    .text  : { *(.text*) }
    .data  : { *(.data*) }
    ASSERT(. <= 0x3800, "probe exceeds 12 sectors loaded by boot.asm")
    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
