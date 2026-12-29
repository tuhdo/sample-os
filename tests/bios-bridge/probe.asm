bits 32
section .entry progbits alloc exec nowrite align=16
global _start
extern bios_putchar, bios_poll_key, bios_ticks, bios_idle
_start:
    mov ebp,0xcafef00d
    mov esi,0x1234fedc
    mov edi,0x55667788
    mov ebx,0x87654321
    mov eax,cr0
    mov [before_cr0],eax
    ; Set page-zero cursor in the BIOS Data Area for a known VGA result.
    mov byte [0x450],0
    mov byte [0x451],0
    push dword 'B'
    call bios_putchar
    add esp,4
    push dword 'I'
    call bios_putchar
    add esp,4
    cmp byte [0xb8000],'B'
    jne fail_video
    cmp byte [0xb8002],'I'
    jne fail_video
    call bios_poll_key
    cmp eax,-1
    jne fail_key
    ; Deliberately cross modes repeatedly before testing stack/registers.
    mov dword [count],128
.repeat:
    call bios_poll_key
    cmp eax,-1
    jne fail_key
    call bios_ticks
    dec dword [count]
    jnz .repeat
    call bios_ticks
    mov [start_tick],eax
    mov dword [count],100
.wait:
    call bios_idle
    call bios_ticks
    cmp eax,[start_tick]
    jne .awake
    dec dword [count]
    jnz .wait
    jmp fail_tick
.awake:
    ; Ask the host to type 'a' through the emulated keyboard.
    mov al,'R'
    out 0xe9,al
.key:
    call bios_poll_key
    cmp eax,-1
    jne .check
    call bios_idle
    jmp .key
.check:
    cmp eax,0x1e61
    jne fail_key
    call bios_poll_key
    cmp eax,-1
    jne fail_key
    cmp ebp,0xcafef00d
    jne fail_regs
    cmp ebx,0x87654321
    jne fail_regs
    cmp esi,0x1234fedc
    jne fail_regs
    cmp edi,0x55667788
    jne fail_regs
    cmp esp,0x90000
    jne fail_regs
    mov ax,fs
    cmp ax,0x18
    jne fail_regs
    mov ax,gs
    test ax,ax
    jnz fail_regs
    mov ax,ds
    cmp ax,0x10
    jne fail_regs
    mov ax,ss
    cmp ax,0x10
    jne fail_regs
    mov ax,es
    cmp ax,0x10
    jne fail_regs
    mov ax,cs
    cmp ax,0x08
    jne fail_regs
    mov eax,cr0
    cmp eax,[before_cr0]
    jne fail_regs
    pushfd
    pop eax
    test eax,0x200
    jnz fail_regs
    sgdt [table_ptr]
    cmp word [table_ptr],31
    jne fail_regs
    cmp dword [table_ptr+2],0x28000
    jne fail_regs
    sidt [table_ptr]
    cmp word [table_ptr],0x7ff
    jne fail_regs
    cmp dword [table_ptr+2],0x30000
    jne fail_regs
    mov al,'P'
    out 0xe9,al
    jmp done
fail_regs: mov al,'G'
    jmp fail
fail_video: mov al,'V'
    jmp fail
fail_key: mov al,'K'
    jmp fail
fail_tick: mov al,'T'
fail: out 0xe9,al
done:
    cli
    hlt
    jmp done
section .data
before_cr0: dd 0
count: dd 0
start_tick: dd 0
table_ptr: times 6 db 0
section .note.GNU-stack noalloc noexec nowrite progbits
