; Test-only floppy loader: load 12 sectors at 0x2000, then enter a
; flat PM kernel with a high GDT and IDT, nonzero FS and null GS.
bits 16
org 0x7c00
jmp 0:boot
boot:
    cli
    xor ax,ax
    mov ds,ax
    mov es,ax
    mov ss,ax
    mov sp,0x7c00
    sti
    mov ax,0x020c
    mov bx,0x2000
    mov cx,2
    xor dh,dh
    int 0x13
    jc $
    cli
    lgdt [gdtr]
    mov eax,cr0
    or al,1
    mov cr0,eax
    jmp 8:run32
bits 32
run32:
    mov ax,0x10
    mov ds,ax
    mov es,ax
    mov ss,ax
    mov esp,0x90000
    cld
    mov esi,gdt
    mov edi,0x28000
    mov ecx,gdt_end-gdt
    rep movsb
    lgdt [new_gdtr]
    lidt [high_idtr]
    mov ax,0x18
    mov fs,ax
    xor ax,ax
    mov gs,ax
    jmp 0x2000
align 8
gdt:
    dq 0,0x00cf9a000000ffff,0x00cf92000000ffff,0x004092000000ffff
gdt_end:
gdtr: dw gdt_end-gdt-1
      dd gdt
new_gdtr: dw gdt_end-gdt-1
          dd 0x28000
high_idtr: dw 0x7ff
           dd 0x30000
times 510-($-$$) db 0
dw 0xaa55
