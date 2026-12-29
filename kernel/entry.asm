bits 32
section .entry progbits alloc exec nowrite align=16
global _start
extern __bss_start, __bss_end, __stack_top, bios_kernel_main
_start:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax
    mov esp, __stack_top
    xor ebp, ebp
    cld
    xor eax, eax
    mov edi, __bss_start
    mov ecx, __bss_end
    sub ecx, edi
    rep stosb
    call bios_kernel_main
.halt:
    cli
    hlt
    jmp .halt
section .note.GNU-stack noalloc noexec nowrite progbits
