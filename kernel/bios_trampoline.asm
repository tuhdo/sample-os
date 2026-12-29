; Link this entire section below 64 KiB. Selector values 08h/10h agree
; with the bootloader. Only the private GDT has selectors 18h/20h below.
section .bios progbits alloc exec write align=16
bits 32

global bios_run16:function
global bios_rm_putchar, bios_rm_key, bios_rm_ticks, bios_rm_idle

; i386 cdecl. Task state, firmware IVT, PIC, PIT and A20 are left alone.
; EDX is a 16-bit routine address; ECX carries its argument through the switch.
bios_run16:
    mov edx, [esp + 4]
    mov ecx, [esp + 8]
    pushfd
    cli
    push ebp
    push ebx
    push esi
    push edi
    push ds
    push es
    push fs
    push gs
    mov [kernel_sp], esp
    sgdt [kernel_gdtr]
    sidt [kernel_idtr]
    mov eax, cr0
    mov [kernel_cr0], eax
    lgdt [bridge_gdtr]
    jmp 0x18:pm16

bits 16
pm16:
    ; Load real-mode-compatible hidden limits *before* clearing PE.
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, rm_stack_end
    mov eax, cr0
    and al, 0xfe
    mov cr0, eax
    jmp 0:rm16

rm16:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, rm_stack_end
    lidt [bios_idtr]
    cld
    mov eax, ecx
    call dx
    cli                         ; firmware IRQs must not enter protected mode
    cld
    ; Do not assume the firmware preserved GDTR or data segments.
    lgdt [cs:bridge_gdtr]
    mov edx, [cs:kernel_cr0]
    mov cr0, edx
    jmp dword 0x08:pm32

bits 32
pm32:
    mov dx, 0x10
    mov ds, dx
    mov ss, dx
    mov esp, [kernel_sp]
    lgdt [kernel_gdtr]
    lidt [kernel_idtr]
    pop gs
    pop fs
    pop es
    pop ds
    pop edi
    pop esi
    pop ebx
    pop ebp
    popfd
    ret

; Each service is a short 16-bit routine entered with IF clear, argument
; in EAX, stack and segments in segment 0. Return the result in EAX.
bits 16
bios_rm_putchar:
    mov bx, 0x0007              ; text page zero, normal foreground
    mov ah, 0x0e
    sti
    int 0x10
    ret

bios_rm_key:
    mov ah, 1                   ; ZF=1 if BIOS typeahead buffer is empty
    sti
    int 0x16
    jz .empty
    xor ah, ah                  ; consume the key just observed
    int 0x16
    movzx eax, ax
    ret
.empty:
    mov eax, -1
    ret

bios_rm_ticks:
    xor ah, ah
    sti
    int 0x1a                    ; CX:DX tick count, AL midnight rollover
    movzx eax, cx
    shl eax, 16
    mov ax, dx
    ret

bios_rm_idle:
    sti                         ; interrupt shadow makes STI;HLT atomic
    hlt                         ; BIOS PIT guarantees a periodic wakeup
    cli
    ret

align 8
bridge_gdt:
    dq 0
    dq 0x00cf9a000000ffff       ; 08: flat 32-bit code
    dq 0x00cf92000000ffff       ; 10: flat 32-bit data/stack
    dq 0x00009a000000ffff       ; 18: 16-bit code, segment-zero window
    dq 0x000092000000ffff       ; 20: 16-bit data/stack, 64 KiB
bridge_gdt_end:
bridge_gdtr: dw bridge_gdt_end - bridge_gdt - 1
             dd bridge_gdt
bios_idtr:   dw 0x3ff           ; 256 legacy four-byte interrupt vectors
             dd 0
kernel_gdtr: times 6 db 0
kernel_idtr: times 6 db 0
kernel_cr0:  dd 0
kernel_sp:   dd 0
align 16
rm_stack:    times 2048 db 0
rm_stack_end:

section .note.GNU-stack noalloc noexec nowrite progbits
