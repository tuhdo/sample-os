# Calling the BIOS from a 32-bit kernel: build a shell one key at a time

In the bootloader chapter of [Operating Systems: From 0 to 1](https://github.com/tuhdo/os01), we use a BIOS interrupt to read a sector from disk. The boot sector in sample-os goes one step further: it enters protected mode. Suppose our 32-bit kernel now wants to print a single letter. Is the BIOS gone?

The firmware is still there. What changed is how the CPU interprets an instruction such as `int 0x10`. To use the old video service, we must visit real mode. To keep running our kernel, we must also find our way back to the next instruction in the 32-bit program. Printing one letter will give us a reason to work out both directions. Once it works, we will use the same machinery to read a key, assemble a command line and let another piece of work run while the user thinks.

You need to be comfortable reading a short C function, an x86 register name and a function call on the stack. You do not need to know the layout of a segment descriptor. We will look at one when we need it.

## 1. Boot the finished shell, then give yourself a workbench

Use Linux with Git, GNU Make, GCC with 32-bit x86 code generation, GNU binutils, NASM, Python 3, and `qemu-system-i386` with SeaBIOS. The kernel does not link to a 32-bit C library. The tests include ordinary host programs, so a working host C compiler and headers are also needed. Use QEMU's **legacy BIOS** here, not an OVMF/UEFI firmware image.

Run these commands in your *host terminal*, starting in a directory where the two new directories do not exist:

```sh
git clone https://github.com/tuhdo/sample-os.git sample-os-reference
cd sample-os-reference
git switch --detach 61f5d18498a068f7a940c0baf9d875c3ba8f0f0e
git worktree add --detach ../sample-os-lab HEAD
make
wc -c disk.img
make run
```

We pinned the implementation so you can follow the same source even if the default branch changes. The image should be 1,474,560 bytes: 2,880 sectors of 512 bytes each. In the **QEMU window**, type `echo a` and press Enter:

```text
sample-os BIOS shell. Type help.
os> echo a
a
os>
```

There are two lowercase `a`s on the screen. The first appeared as you pressed the key; the second appeared only after you pressed Enter. The BIOS did not decide to print the word twice. By the end, we will be able to point to the two different places in C responsible for those two letters.

Close the QEMU window. If your machine has no display, `make test-boot` boots the same image, types through the emulated keyboard and reads the text screen back. It checks the **finished** shell, not the unfinished experiments below. You can follow those experiments on a machine with a display, or read their expected output and run the tests in section 8.

## 2. Print two characters, without a shell

In your host terminal, move to the disposable copy:

```sh
cd ../sample-os-lab
```

For the following experiments, edit only [`kernel/shell_main.c`](../kernel/shell_main.c) in **sample-os-lab**. Leave the three `#include` lines in that file. Replace the entire `shell_main` function with:

```c
void shell_main(void)
{
    bios_putchar('A');
    bios_putchar('B');
    for (;;)
        bios_idle();
}
```

Run `make run` again. After the firmware's boot messages you should see:

```text
AB
```

No prompt this time: we removed the call which prints it. The second letter is the interesting one. For `B` to appear, the first call must have given control back to the C program. The final loop waits for interrupts in real mode and returns to C to wait again; it will not read a command. Close the window before rebuilding.

Who called our function in 32-bit mode in the first place? The [boot sector](../bootloader/shell/boot.asm) reads the flat kernel into memory at `0x2000`, sets bit 0 of control register `CR0`, then jumps to the kernel entry. Bit 0 is **PE**, protection enable. The [entry code](../kernel/entry.asm) sets up a 32-bit stack, clears the uninitialized data area, and calls the [kernel initializer](../kernel/kernel.c). The initializer installs the kernel's segment table and initial task state segment, then calls `shell_main`. It does **not** start the older example's interrupt handlers or timer. For now, the BIOS still looks after the keyboard and timer hardware.

What did `bios_putchar('A')` actually ask the BIOS to do? Here is the 16-bit routine in [`bios_trampoline.asm`](../kernel/bios_trampoline.asm), without its comments:

```nasm
bios_rm_putchar:
    mov bx, 0x0007
    mov ah, 0x0e
    sti
    int 0x10
    ret
```

`int 0x10` selects the video service. `AH = 0x0e` selects its teletype function, which writes the character in `AL` and advances the cursor. `BH = 0` selects display page zero; `BL = 7` supplies a foreground color for modes which use it. The caller has already put ASCII `A` (`0x41`) in `AL`. Writing `AH` does not overwrite `AL`: at the interrupt, `AX = 0x0e41`. We will come back to `sti` when the interrupt table is ready.

Why not put these instructions in our C function using inline assembly? In real mode, interrupt 16 *decimal* (`0x10`) selects entry 16 in the BIOS **interrupt vector table** (IVT). Each entry contains a 16-bit offset and a 16-bit segment. The processor finds this entry at byte offset `4 × 0x10 = 0x40` in the table, then transfers control to that address. In 32-bit protected mode, the same instruction consults the **interrupt descriptor table** (IDT) and expects a different kind of entry: an eight-byte gate for a handler supplied by the protected-mode environment. It does not fetch the BIOS segment:offset pair. A different assembler spelling cannot fix that difference. We could write directly to VGA memory to display the letter. That would solve the screen problem, but it would not read the next key. A working round trip gives us access to both services.

## 3. Find a place where the same instructions can be reached

The code that takes the CPU into real mode, calls the routine and takes it back out is often called a **trampoline**. Before reading its instructions, find it in the built kernel:

```sh
nm -n build/shell/kernel.elf | grep -E ' (_start|bios_run16|pm16|rm16|bios_rm_putchar|rm_stack|rm_stack_end|__stack_top)$'
```

We keep `kernel.elf` because it has symbol names. The floppy gets the flat bytes exported from that ELF, not the headers and symbol table. Read the address column of `nm` as hexadecimal. Here is part of one build of the *reference* kernel; the lab's changed C function and your compiler can move the addresses:

```text
00002000 T _start
00002830 T bios_run16
0000286e t pm16
0000288e t rm16
000028ec T bios_rm_putchar
00002970 t rm_stack
00003170 t rm_stack_end
000340e0 B __stack_top
```

The boot sector is loaded by the BIOS at `0x7c00`. Our [linker script](../kernel/shell.lds) puts the first kernel instruction at `0x2000`, below that boot sector. The kernel's `.bios` section, including a private stack, must end by `0x7000`; this leaves room for the bootloader's stack below `0x7c00`. It leaves the IVT at `0x0000–0x03ff` and the BIOS data area starting at `0x0400` alone. The boot sector also checks that the **sector-rounded** load will fit. The ordinary C stack lives higher in memory.

Which stack can the trampoline use with `SS = 0` and a 16-bit stack pointer? In real mode the address is `segment × 16 + offset`. With segment zero we can name addresses from `0x0000` through `0xffff`. The sample real-mode stack top, `0x3170`, fits. The C stack top, `0x340e0`, does not: using just its low 16 bits would silently select `0x40e0`, another place entirely. Real mode can address memory above 64 KiB with a different segment. **This implementation** deliberately puts all of its real-mode instructions, data and stack in segment zero, so a simple 16-bit offset suffices. The difference `0x3170 - 0x2970 = 0x800` gives the private stack 2,048 bytes. It grows toward lower addresses.

## 4. Follow the first call across the boundary

Open [the complete trampoline](../kernel/bios_trampoline.asm) alongside this section. Look for four labels: `bios_run16`, `pm16`, `rm16` and `pm32`. The snippets below are landmarks in that file, not a replacement implementation.

**Start in the C caller.** The [wrapper](../kernel/bios.c) calls `bios_run16(bios_rm_putchar, (unsigned char)ch)`. The first argument is the address of our tiny 16-bit routine. It is *not* a C function pointer that the compiler should call directly. The second argument is the character. At the entry to `bios_run16`, the stack looks like this:

```text
ESP + 8    argument: the character
ESP + 4    address of the 16-bit routine
ESP        return address in 32-bit code
```

That return address is where we want to go when the BIOS finishes. Leave it on this stack. The bridge takes the routine address into `EDX` and the argument into `ECX`, saves the caller's flags and registers that must survive a C call, and records the resulting `ESP` in `kernel_sp`. Now we can give the BIOS a different stack without copying the C stack. Coming back to the saved `ESP` is enough, provided nothing writes over the old memory.

**Reach 16-bit code while still in protected mode.** A protected-mode segment register such as `CS` holds a *selector*. It selects a descriptor in a table; that descriptor says where the segment starts, how far it extends and, for a code segment, whether instructions default to 16 or 32 bits. The bridge saves the locations and limits of the caller's tables (`sgdt`, `sidt`) and the original `CR0`. Then:

```nasm
    lgdt [bridge_gdtr]
    jmp 0x18:pm16
```

`lgdt` installs a small temporary **global descriptor table**, or GDT. It does not reload `CS`. The far jump supplies both a selector and an offset; the CPU reloads `CS` from selector `0x18`, which in **this table** describes a 16-bit code segment starting at zero. We are now executing 16-bit instructions, but PE is still set. The line `bits 16` tells NASM how to *encode* those instructions. It does not switch the processor's mode.

At `pm16`, selector `0x20` describes a data/stack segment with base zero and limit 0xffff. The last valid offset is 0xffff, so the segment is 64 KiB long. The bridge loads the segment registers and sets `ESP` to `rm_stack_end`. A segment register has hidden cached attributes as well as the selector you can see. Loading the compatible descriptors **before** clearing PE avoids carrying the old, wide kernel segment limits into the transition.

**Enter real mode and make the interrupt usable.** Now the instructions really do clear PE:

```nasm
    mov eax, cr0
    and al, 0xfe
    mov cr0, eax
    jmp 0:rm16
```

`0xfe` is binary `11111110`, so only bit 0 is cleared. The far jump reloads `CS` under real-mode rules. This time `0` in `0:rm16` is a real-mode segment, not a selector. At `rm16`, the bridge sets the other segments to zero, establishes its stack, and executes `lidt [bios_idtr]`. That operand specifies base zero and limit `0x3ff`: the last byte of 256 four-byte IVT entries.

Why not accept keyboard interrupts throughout these operations? Imagine a key arriving after we change modes but before its interrupt table and stack are ready. The CPU would attempt to deliver the interrupt using the environment it has *right then*. The protected-mode caller therefore enters with maskable interrupts disabled. Once in real mode with the IVT and stack installed, the character routine can use `sti` to allow hardware interrupts. The explicit `int 0x10` is a software instruction; it does **not** need `sti` in order to execute. The keyboard and timer hardware are a different matter.

Finally `mov eax, ecx` supplies our character and `call dx` calls the routine by its 16-bit offset. We can see now why `bios_rm_putchar` had to fit in the low window. The BIOS video handler runs and returns from the interrupt. Our character routine's `ret` returns to the instruction after `call dx`, still in real mode, on the private stack. That `ret` is **not** the one that returns to C.

**Return to the instruction after the C call.** The bridge disables maskable interrupts again and reloads its temporary GDT. It uses a `cs:` override for the saved state because it should not assume a BIOS routine preserved the data segments. It restores the original `CR0` (with PE set) and far-jumps to selector `0x08`, the temporary table's flat 32-bit code segment. At `pm32`, it loads flat data and stack selector `0x10`, restores `ESP` from `kernel_sp`, and reinstalls the caller's original GDT and IDT. The saved registers and flags can now be popped from the original stack. The last `ret` consumes the original **32-bit** return address. For services which return a value, `EAX` carries it out to C.

Trace just the two stacks to check the order:

```text
32-bit caller's stack: return to C | saved registers      [parked]
16-bit private stack:                return from routine | BIOS interrupt frame
                                        ^ ret               ^ iret
32-bit caller's stack: return to C | restore registers
                        ^ final ret
```

This is a mode switch, not a task switch. It is the same CPU doing work for the same caller. Syslinux solves a more general version of this problem: its [BIOS callback](https://kernel.googlesource.com/pub/scm/boot/syslinux/syslinux/+/81ad566f155fac31089fde69c87059b217e7e9b6/core/callback.inc) looks up an IVT entry and builds a real-mode call frame, and its [mode-switch code](https://kernel.googlesource.com/pub/scm/boot/syslinux/syslinux/+/81ad566f155fac31089fde69c87059b217e7e9b6/core/pm.inc) changes environments. Our bridge is independently written. It has a few named routines and literal interrupt instructions so we can follow one complete trip.

## 5. Read one key without making everybody wait

Output was easy to arrange: we knew which letter we wanted. With input we do not know if a key has been pressed yet. The BIOS keyboard service offers two distinct operations: **check** whether a key is waiting (`INT 16h, AH=01h`), and **read** the next key (`INT 16h, AH=00h`). The latter waits if the buffer is empty. Why not just let it wait? Our C caller would never get another turn until someone typed. That is fine for a keyboard test; it will not be fine for a shell which also has other work.

The routine `bios_rm_key` checks first. Immediately after its first `int 0x16`, it branches on the zero flag. Set means no key; the routine returns `-1` in `EAX`. Otherwise it performs the second interrupt to consume the key. Because there is only one consumer, no other reader can take the key between those calls. The BIOS returns two bytes: a scan code in `AH` and a character in `AL`. `movzx eax, ax` zero-extends this word so it cannot be mistaken for the negative empty result. For the lowercase `a` on our test keyboard, `AX = 0x1e61`: `0x1e` is the scan code and `0x61` is ASCII `a`.

Replace the lab's `shell_main` again:

```c
void shell_main(void)
{
    bios_putchar('>');
    for (;;) {
        int key = bios_poll_key();
        if (key >= 0) {
            unsigned char ch = (unsigned char)key;
            if (ch >= ' ' && ch <= '~')
                bios_putchar((char)ch);
        }
        bios_idle();
    }
}
```

Build and boot with `make run`. Type `a`. You should see `>a`, without pressing Enter. Press Enter now: nothing should happen. This program has not forgotten how to display a newline. It deliberately accepts only printable ASCII, and Enter is the carriage-return character, `0x0d`. Notice the order of the two tests. If we converted to an unsigned byte *before* checking for `-1`, an empty keyboard would look like the byte `0xff`.

What wakes the CPU after a poll which found nothing? [`bios_idle`](../kernel/bios.c) uses the same trampoline but it does **not** call a BIOS software interrupt. Its 16-bit routine runs `sti; hlt`. A maskable interrupt cannot be delivered in the gap immediately after `sti`; the processor reaches `hlt` before accepting it. The next enabled hardware interrupt, such as the keyboard or periodic timer, wakes the CPU. Its firmware handler runs and returns. The idle routine disables maskable interrupts and returns through the bridge. In protected mode this teaching kernel leaves them disabled; placing the same `hlt` there and expecting the maskable timer to wake it would be a mistake.

## 6. Turn individual keys into a command

Close QEMU. We no longer want to treat Enter like a key to ignore. We want it to mean “the line is complete.” Try the real line reader, still **without** the scheduler:

```c
void shell_main(void)
{
    shell_init();
    for (;;) {
        shell_step();
        bios_idle();
    }
}
```

Run `make run`. Type `echo ax`, press Backspace, then press Enter. The screen should show:

```text
os> echo a
a
os>
```

Look at [`shell_step`](../kernel/shell.c). Each call polls **one** key, so each call has to leave the partial line somewhere for the next one to find. The state is a 64-byte array `line` and a count `length`, both outside the function. After the printable characters in `echo ax`, the state looks like this:

```text
index     0   1   2   3   4   5   6
line      e   c   h   o  ' '  a   x        length = 7
```

Each new character is stored at `line[length++]` and immediately passed to `bios_putchar`. That accounts for the first `a` on screen. Backspace reduces `length` to 6; there is no need to clear the old `x` in memory. But moving a screen cursor left would leave the old `x` visible. To erase it the code outputs three characters: `'\b'` moves left, a space overwrites the old character, and a second `'\b'` moves back over that space.

Enter arrives as `'\r'`. The shell outputs `"\r\n"` (go to the start of the line, then down one line), writes a zero terminator at `line[6]` over the old `x`, and calls `execute(line)`. The command parser finds the first space and replaces it with a zero byte. Now the same array contains two strings: `echo\0a\0`. A pointer named `args` points at the `a`. The `echo` case calls `write_text(args)`, which visits each byte and calls our BIOS output routine. There is the *second* `a`. One was the editor acknowledging a key; the other is the result of executing a command.

Why is the limit 63 printable characters and not 64? The last byte must be available for the zero terminator. If a 64th printable character arrives, the shell marks the line as too long and discards input through Enter, including Backspace. At Enter it reports `Line too long (63 characters max).` and gives a fresh prompt. Executing the first 63 characters of an unintended command would be worse than asking the user to type it again.

Try another command before closing QEMU:

```text
os> demo
Background job queued.
os> tasks
background: 0/8
```

Wait a second and type `tasks` again. Still `0/8`. The prompt works, the clock is running, and the job is queued. Why does none of that make the job run?

## 7. Give the background job a turn

Open `shell_background_step` at the end of [`shell.c`](../kernel/shell.c). One call increases the count by **one** if the demo is active and not yet finished. The command `demo` only sets the starting state. Our current loop calls `shell_step` but never calls `shell_background_step`. The firmware timer knows nothing about C functions named “background.”

For two functions which should run equally often, we could simply call one after the other. Suppose instead that we want two keyboard polls for every one background step, and want a rule to decide which goes first when both are due. Use two *periodic jobs*. Here a job is just a callback plus a few numbers, not a process with its own stack.

Close QEMU. In the lab's `kernel/shell_main.c`, replace the experimental function with this version:

```c
void shell_main(void)
{
    struct sched_job jobs[] = {
        { .step = shell_step,            .period = 2, .deadline = 1 },
        { .step = shell_background_step, .period = 4, .deadline = 3 }
    };
    unsigned tick = 0;
    shell_init();
    for (;;) {
        for (unsigned turn = 0; turn < 4; ++turn)
            sched_dispatch(jobs, sizeof jobs / sizeof jobs[0], tick++);
        bios_idle();
    }
}
```

This is the [finished loop](../kernel/shell_main.c), with the source comment omitted. Imagine the first four dispatches. Each job's first **release** (the first turn on which it may run) is zero because we omitted that field from the initializer. The keyboard's period of 2 means its releases are 0, 2, 4, … . Its relative deadline of 1 makes the first job due by turn `0 + 1 = 1`. The background job's first deadline is `0 + 3 = 3`. The dispatcher chooses the ready job with the **earliest absolute deadline**, or EDF:

| Logical turn | Jobs ready, with absolute deadlines | What runs | Next release of selected job |
|---:|---|---|---:|
| 0 | keyboard (1), background (3) | keyboard: poll one key | 2 |
| 1 | background (3) | background: one step if active | 4 |
| 2 | keyboard (3) | keyboard: poll one key | 4 |
| 3 | neither | nothing | — |

Make a prediction before reading on. At turn 4, which callback runs first? Both are ready again. Their deadlines are now 5 and 7; the keyboard wins. At turn 5, the background callback runs. Notice that its first release moved from 0 to **4**, not to 5 just because it actually ran on turn 1. [`sched_dispatch`](../kernel/scheduler.c) keeps each job on its original period. If several releases pass before a callback can run, the dispatcher calls it once and schedules its next future release. The firmware keyboard buffer is separate.

These are **logical turns**, not hardware timer ticks or milliseconds. `tick++` advances once for every dispatch attempt, even if no callback was ready. After four attempts the kernel uses `bios_idle()` to wait for an interrupt. A keyboard IRQ can wake it as well as a timer IRQ. The shell command `ticks`, in contrast, uses BIOS `INT 1Ah, AH=00h`: the 16-bit routine combines `CX:DX` into a 32-bit count of firmware ticks since midnight (normally about 18.2 per second). That count wraps at midnight. It is not the clock used for EDF here.

Run `make run`, enter `demo`, and take your hands off the keyboard for a second. Then enter `tasks`:

```text
os> demo
Background job queued.
os> tasks
background: 8/8
```

No key was needed to do those eight steps. A periodic interrupt can wake the idle loop even with an empty keyboard buffer; `shell_step` polls, finds nothing, and returns. That return matters. This dispatcher is **cooperative**: it calls `job->step()` on the current C stack and does not interrupt it. A callback which waits indefinitely would prevent the dispatcher from calling the next job, no matter how early its deadline. Eight steps here means eight calls to a C function, not eight OS threads or a hard real-time guarantee.

## 8. Check what the screen cannot tell you

Close QEMU. Return to the unchanged reference copy to run the tests against the original program:

```sh
cd ../sample-os-reference
make test
python3 tests/bios-bridge/run.py
```

Three different questions are worth asking, because passing one does not answer the others:

* **Would the command parser and scheduler work if the keyboard and display were already correct?** The [shell test](../tests/test_shell.c) feeds synthetic keys to the actual C code and records its output; the [scheduler test](../tests/scheduler_test.c) supplies release times and checks which callback ran. These run as host programs and do not switch CPU modes.
* **Does a key reach the program in a booted machine?** The [boot test](../tests/boot_shell.py) starts QEMU, sends a key through the emulated keyboard, and reads back the VGA text page. It edits `echo hellx` with Backspace and `o`, checks the resulting `hello`, runs the background job, and checks that the firmware clock advances. This test would not pass merely because our host-side character buffer contains the right bytes.
* **Does the BIOS call return with the caller's environment intact?** The [bridge probe](../tests/bios-bridge/probe.asm) links the actual trampoline into a small guest with known register and table values. It writes `B` and `I` through the BIOS and checks their VGA cells, repeats 128 empty-key and clock-call pairs, checks idle wakeup, and consumes a single injected `a` as `0x1e61`. Finally it compares the stack, saved registers, segment selectors, flags bit IF, `CR0` and descriptor-table pointers to the expected values. The runner should print `pc: PASS` and `q35: PASS` followed by the operations it checked.

If you still see the old task demonstration instead of `os>`, check which image QEMU is booting: `make run` uses `disk.img`; `make legacy` builds a separate `legacy.img`. If the screen shows the prompt but `tasks` stays at `0/8`, check which version of `shell_main` you last built. If your host cannot show a QEMU window, a successful `make test-boot` distinguishes a host-display problem from a guest which never printed the prompt.

There is a boundary to this technique. The BIOS still owns the interrupt vectors, programmable interrupt controller, timer and keyboard on this path. Our kernel runs on one CPU, at ring 0, with paging off and ordinary protected-mode hardware interrupts disabled. A second caller would overwrite the single saved stack pointer. A remapped interrupt controller would deliver hardware interrupts to vectors the firmware does not expect. Clearing IF masks neither a nonmaskable interrupt nor a machine check; this example does not handle one arriving while the tables and modes are changing. A machine with only native UEFI does not provide this legacy boot environment. See the [bridge contract](bios-bridge.md) before trying to combine this code with another kernel.

One last exercise: return to the lab with `cd ../sample-os-lab`. In its `kernel/shell_main.c`, change **only** the background period from 4 to 8. Make a table for turns 0 through 7. At turn 5, does the background callback run? Now boot the lab and try `demo` again. The command still takes eight background calls to finish; what changed is how often it can get one. You did not need to change an interrupt vector, the BIOS clock, or even a line of assembly to change that policy.
