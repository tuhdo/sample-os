; A BIOS floppy loads this sector at 0x7c00. Load the flat shell kernel
; sector by sector; no ELF header offsets or track-crossing reads.
bits 16
org 0x7c00

%define KERNEL 0x2000
%define LOAD_LIMIT 0x7000       ; leave 3 KiB below 0x7c00 for the boot stack
%if KERNEL_SECTORS < 1 || KERNEL + KERNEL_SECTORS * 512 > LOAD_LIMIT
    %error "shell kernel exceeds the low-memory load window"
%endif

    jmp 0:start                 ; BIOS may have entered at 07c0:0000
start:
    cli
    xor ax, ax
    mov ss, ax
    mov sp, 0x7c00
    mov ds, ax
    mov es, ax
    cld
    mov [drive], dl             ; use the boot drive passed by the BIOS
    sti
    mov bx, KERNEL
    mov di, KERNEL_SECTORS
    mov cx, 2                   ; cylinder 0, sector 2 (sector 1 is this loader)
    xor dh, dh                  ; 1.44 MiB floppy: 2 heads, 18 sectors per track
.read:
    mov si, 3
.retry:
    mov dl, [drive]
    mov ax, 0x0201              ; INT 13h: read one sector into ES:BX
    int 0x13
    jnc .next
    xor ax, ax
    mov dl, [drive]
    int 0x13                    ; reset before retry
    dec si
    jnz .retry
    mov ax, 0x0e45              ; display 'E' on unrecoverable disk error
    xor bx, bx
    int 0x10
.stop:
    cli
    hlt
    jmp .stop
.next:
    add bx, 512
    inc cl
    cmp cl, 19
    jb .same_track
    mov cl, 1
    xor dh, 1
    jnz .same_track
    inc ch
.same_track:
    dec di
    jnz .read

    cli                         ; no protected-mode IRQ handlers in this kernel
    lgdt [gdtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp dword 0x08:KERNEL       ; protected-mode entry in kernel/entry.asm

drive: db 0
align 8
gdt:
    dq 0, 0x00cf9a000000ffff, 0x00cf92000000ffff ; null, flat 32-bit code/data
gdtr:
    dw $ - gdt - 1
    dd gdt
times 510 - ($-$$) db 0
dw 0xaa55
