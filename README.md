# Sample Operating System

A teaching OS from [Operating Systems: From 0 to 1](https://github.com/tuhdo/os01).
The default image boots an interactive shell. Commands run in 32-bit protected
mode; the kernel briefly switches to real mode for the BIOS keyboard, screen
and clock, then resumes the same C call. No native keyboard or display driver
is needed for this path.

For a step-by-step lab, start with [Calling the BIOS from a 32-bit kernel](docs/tutorial.md). You will print two characters, read one key, and give a background job its first turn.

## Build and boot

On Linux, install GNU Make, GCC with 32-bit x86 code generation, GNU binutils,
NASM, and QEMU's x86 system emulator with SeaBIOS. The shell kernel does not
link to libc or need 32-bit userspace libraries.

```sh
make           # build the 1.44 MiB disk.img floppy
make run       # boot it; type in the QEMU display window
```

At the `os>` prompt try:

```text
os> echo hello
hello
os> demo
Background job queued.
os> tasks
background: 8/8
```

`help` lists commands, `ticks` reads the firmware clock, and Backspace edits
the current line. The demo takes eight background dispatches to finish and
keeps progressing while you aren't typing. The shell accepts up to 63
printable ASCII characters per command. It rejects a longer line rather than
executing a truncated command.

## How the parts fit

* [Floppy boot sector](bootloader/shell/boot.asm): reads the exact number of
  kernel sectors from the boot drive into physical address 0x2000. Unlike the
  historical loader, this one loads a flat binary, so ELF file offsets don't
  become memory addresses. Its size check protects the boot sector and stack.
* [Kernel entry](kernel/entry.asm): loads flat segments and clears BSS before
  calling sample-os's [kernel initializer](kernel/kernel.c). Both boot paths
  use its original GDT builder and initial TSS. The shell leaves the PIC,
  PIT and keyboard under firmware control; it does not start the LAPIC demo.
* [BIOS bridge](docs/bios-bridge.md): saves the protected-mode caller,
  loads a segment-zero stack and the firmware interrupt table, invokes the
  service, and switches back. The bridge document traces the Syslinux source
  and describes the limits of this implementation.
* [Scheduling loop](kernel/shell_main.c): two periodic, run-to-completion
  callbacks share one stack. At each logical tick, the dispatcher selects the
  ready job with the earliest absolute deadline. The shell polls a single key
  and returns; the background job advances the demo by one step. Every four
  logical ticks, the kernel sleeps in firmware until a timer or keyboard IRQ.
  These are dispatch turns, not milliseconds, preemptive threads, or a
  hard real-time guarantee.

This is a **legacy BIOS** example for a single x86 CPU with paging off. A
UEFI-only machine without legacy/CSM boot will not run this floppy. The
protected-mode part runs with maskable interrupts disabled. Don't use the
bridge from a native IRQ handler, after remapping the PIC, or on a second CPU.
Physical hardware has not been tested.

## Tests and the earlier demo

```sh
make test       # host scheduler/shell checks + a real QEMU boot (Python 3)
make qemu-gdb   # wait at reset for GDB on localhost:26000
make legacy     # original protected-mode TSS/interrupt/LAPIC demo -> legacy.img
```

The boot test sends PS/2 key events through QEMU and reads the VGA text page
for the response, including an edited command and background-job progress.
For an actual screenshot of the test guest, run
`python3 tests/boot_shell.py disk.img --screenshot shell.png`.
Use `build/shell/kernel.elf` for GDB symbols. The two images are separate:
the old example's timer and interrupt experiment does not run behind the shell.
