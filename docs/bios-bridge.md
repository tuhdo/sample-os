# Calling BIOS from the 32-bit kernel

The shell runs in 32-bit protected mode. Its keyboard, screen and clock calls
return to the same C caller after a short visit to real mode. This targets
legacy PC BIOS (including QEMU with SeaBIOS), **not** native UEFI.

In [Syslinux 6.03's callback.inc](https://kernel.googlesource.com/pub/scm/boot/syslinux/syslinux/+/81ad566f155fac31089fde69c87059b217e7e9b6/core/callback.inc),
`core_intcall` looks up the interrupt's far address in the IVT and builds
a real-mode call frame. [pm.inc](https://kernel.googlesource.com/pub/scm/boot/syslinux/syslinux/+/81ad566f155fac31089fde69c87059b217e7e9b6/core/pm.inc)
implements the mode changes, maintains separate stacks, and also supports
protected-mode interrupt forwarding. These files carry GPL-2.0-or-later
notices. The teaching bridge here was written independently: it uses fixed
real-mode routines with literal INT instructions, not Syslinux's callback
frame, GDT, interrupt forwarding or A20 machinery.

## A round trip

1. `bios_run16` saves the C caller's stack, callee-saved registers, data
   selectors, EFLAGS, GDTR, IDTR and CR0. A temporary GDT provides a 16-bit
   code segment and 64-KiB data segments.
2. A far jump selects 16-bit protected-mode code. The bridge loads compatible
   data/stack descriptors, clears CR0.PE, then far-jumps into segment zero.
   Once in real mode it installs the BIOS IVT (base 0, limit 0x3ff) and
   uses its own 2-KiB stack.
3. The selected routine enables maskable interrupts in real mode. IRQs can
   now reach the firmware; the keyboard and BIOS clock need this. Teletype
   uses INT 10h/AH=0Eh on text page 0, key polling uses INT 16h/AH=01h then
   00h if a key is ready, and the clock uses INT 1Ah/AH=00h. Idle executes
   STI immediately followed by HLT and wakes on any enabled interrupt.
4. With maskable interrupts disabled again, the bridge reloads its GDT,
   restores CR0, far-jumps to flat 32-bit code, then restores the caller's
   tables, stack, registers and EFLAGS. EAX carries the result back to C.

## Contract

- One boot CPU, ring 0, paging off, CR0.PE on. Flat 32-bit selectors 0x08
  (code) and 0x10 (writable data/stack), with DS/SS using 0x10 on entry.
  No protected-mode IRQs: enter with IF clear. No calls from interrupt
  handlers or concurrent threads; the saved state and real stack are shared.
- The loader/linker must reserve the entire `.bios` section in ordinary
  writable, executable RAM below 0x10000, outside the IVT, BIOS data area
  and loader/PM stack. Real-mode code, stack and tables are addressed in
  segment zero. The bridge does not toggle A20 or touch TR/LDT.
- Leave the BIOS PIC vector mapping and masks, PIT frequency, keyboard
  state, interrupt vectors and firmware data intact. Do not arm a local
  APIC IRQ, install native IRQ handlers, or start other CPUs on this path.
  The transition assumes no NMI or machine check arrives while the CPU
  switches tables and modes: CLI masks neither. This is not a bridge for
  a protected-mode kernel that must handle these events. Do not use it to call arbitrary firmware
  after taking ownership of these devices.
- `bios_poll_key()` returns -1 or a BIOS key word (scan code in AH, ASCII
  in AL); it is nonblocking with a single consumer. `bios_putchar()` does
  not expand LF to CRLF. `bios_ticks()` returns roughly 18.2 ticks/second
  on a standard PC; it wraps at midnight and the BIOS call consumes the
  rollover indicator. Do not treat it as a monotonic deadline clock.
- To add a firmware service, add a short `bits 16` routine to the trampoline
  and a typed wrapper in `bios.c`. Keep ordinary kernel pointers in protected
  mode; a service taking a buffer needs an explicitly reserved real-mode
  buffer and its segment:offset. Native disk, USB and UEFI support are
  outside this example.

## Optional firmware and ABI regression

Run `python3 tests/bios-bridge/run.py` from the repository root. It requires
Python 3, NASM, GNU binutils with ELF32/i386 support, GCC with `-m32`
freestanding support, and `qemu-system-i386` with SeaBIOS and VGA firmware.
No C runtime, KVM, root privileges or display is needed. If using nondefault
tools, set `CC`, `LD`, `OBJCOPY`, `NASM`, `QEMU` to their executable paths;
`QEMU_FIRMWARE_DIR` can point at a custom QEMU firmware directory.

This test builds the **actual** bridge into a small fixture instead of booting
the shell. On both i440FX and Q35 it checks the first two VGA cells, repeats
128 empty-key and clock-call pairs, waits for the BIOS tick to advance using
idle, injects one emulated keypress, and verifies its scan code, ASCII byte
and consumption. It then checks the protected stack, callee-saved registers,
segment selectors, CR0, IF, GDTR and IDTR. Images are temporary.
