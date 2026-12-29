# Default: the BIOS-shell image. The earlier TSS/LAPIC demo is "make legacy".
.DEFAULT_GOAL := all
BUILD := build/shell
QEMU ?= qemu-system-i386
NASM ?= nasm
HOSTCC ?= cc
OBJCOPY ?= objcopy
CFLAGS := -m32 -march=i386 -std=c11 -Os -g -Wall -Wextra -Werror \
          -ffreestanding -fno-pie -fno-stack-protector -fno-asynchronous-unwind-tables
SOURCES := bios scheduler shell shell_main kernel gdt
OBJS := $(addprefix $(BUILD)/,$(addsuffix .o,$(SOURCES))) $(BUILD)/entry.o $(BUILD)/bios_trampoline.o
DRIVE := -drive file=disk.img,if=floppy,format=raw,readonly=on -boot order=a

.PHONY: all disk run test test-host test-boot qemu-gdb clean legacy
all disk: disk.img

$(BUILD):
	mkdir -p $@

# These two modules are shared with the original GCC/Intel-asm demo.
$(BUILD)/kernel.o $(BUILD)/gdt.o: CFLAGS += -std=gnu11 -masm=intel -DSAMPLE_BIOS_SHELL

$(BUILD)/%.o: kernel/%.c | $(BUILD)
	$(CC) $(CFLAGS) -MMD -MP -c $< -o $@

$(BUILD)/%.o: kernel/%.asm | $(BUILD)
	$(NASM) -f elf32 -g -F dwarf $< -o $@

$(BUILD)/kernel.elf: $(OBJS) kernel/shell.lds
	$(LD) -m elf_i386 -T kernel/shell.lds -o $@ $(OBJS)

$(BUILD)/kernel.bin: $(BUILD)/kernel.elf
	$(OBJCOPY) -O binary $< $@

$(BUILD)/boot.bin: bootloader/shell/boot.asm $(BUILD)/kernel.bin
	$(NASM) -f bin -DKERNEL_SECTORS=$$((($$(wc -c < $(BUILD)/kernel.bin) + 511) / 512)) $< -o $@

disk.img: $(BUILD)/boot.bin $(BUILD)/kernel.bin
	dd if=/dev/zero of=$@ bs=512 count=2880 status=none
	dd if=$(BUILD)/boot.bin of=$@ conv=notrunc status=none
	dd if=$(BUILD)/kernel.bin of=$@ bs=512 seek=1 conv=notrunc status=none

run: disk.img
	$(QEMU) $(DRIVE)

qemu-gdb: disk.img
	$(QEMU) $(DRIVE) -S -gdb tcp:127.0.0.1:26000

test: test-host test-boot

test-host: | $(BUILD)
	$(HOSTCC) -std=c11 -Wall -Wextra -Werror -Ikernel tests/scheduler_test.c kernel/scheduler.c -o $(BUILD)/test-scheduler
	$(BUILD)/test-scheduler
	$(HOSTCC) -std=c11 -Wall -Wextra -Werror -Ikernel tests/test_shell.c kernel/shell.c -o $(BUILD)/test-shell
	$(BUILD)/test-shell

test-boot: disk.img
	python3 tests/boot_shell.py --qemu "$(QEMU)" disk.img

legacy:
	mkdir -p build/boot build/kern
	$(MAKE) -C bootloader
	$(MAKE) -C kernel
	$(OBJCOPY) -S build/kern/kernel build/kern/legacy.elf
	@test $$(wc -c < build/kern/legacy.elf) -le $$((35 * 512)) || { echo "legacy kernel exceeds loader capacity"; exit 1; }
	dd if=/dev/zero of=legacy.img bs=512 count=2880 status=none
	dd if=build/boot/bootloader of=legacy.img conv=notrunc status=none
	dd if=build/kern/legacy.elf of=legacy.img bs=512 seek=1 conv=notrunc status=none

clean:
	$(RM) -r build disk.img legacy.img

-include $(OBJS:.o=.d)
