#!/usr/bin/env python3
"""Boot the guest register/firmware regression probe, then type 'a' via QEMU."""
from pathlib import Path
import os
import subprocess
import tempfile
import time

HERE = Path(__file__).resolve().parent
KERNEL = HERE.parents[1] / "kernel"
FAILURES = {b"V": "VGA output", b"K": "keyboard", b"T": "timer", b"G": "CPU state"}


def build(directory):
    def run(*cmd):
        subprocess.run(cmd, cwd=directory, check=True)

    nasm = os.environ.get("NASM", "nasm")
    run(nasm, "-f", "bin", HERE / "boot.asm", "-o", "boot.bin")
    run(nasm, "-f", "elf32", HERE / "probe.asm", "-o", "probe.o")
    run(nasm, "-f", "elf32", KERNEL / "bios_trampoline.asm", "-o", "trampoline.o")
    run(os.environ.get("CC", "gcc"), "-m32", "-ffreestanding", "-fno-pie",
        "-fno-stack-protector", "-c", KERNEL / "bios.c", "-o", "bios.o")
    run(os.environ.get("LD", "ld"), "-m", "elf_i386", "-T", HERE / "probe.ld",
        "probe.o", "bios.o", "trampoline.o", "-o", "probe.elf")
    run(os.environ.get("OBJCOPY", "objcopy"), "-O", "binary", "probe.elf", "probe.bin")

    with (directory / "disk.img").open("wb") as image:
        image.write((directory / "boot.bin").read_bytes())
        image.write((directory / "probe.bin").read_bytes())
        image.truncate(1440 * 1024)


def check(directory, machine):
    marker = directory / ("port-" + machine)
    qemu = [os.environ.get("QEMU", "qemu-system-i386")]
    if os.environ.get("QEMU_FIRMWARE_DIR"):
        qemu += ["-L", os.environ["QEMU_FIRMWARE_DIR"]]
    qemu += ["-machine", machine + ",accel=tcg", "-display", "none", "-nic", "none",
             "-no-reboot", "-boot", "order=a", "-monitor", "stdio", "-serial", "none",
             "-drive", "file=disk.img,if=floppy,format=raw,readonly=on",
             "-debugcon", "file:" + str(marker)]

    with subprocess.Popen(qemu, cwd=directory, stdin=subprocess.PIPE,
                          stdout=subprocess.DEVNULL) as guest:
        def expect(expected):
            deadline = time.monotonic() + 15
            seen = b""
            while time.monotonic() < deadline:
                seen = marker.read_bytes() if marker.exists() else b""
                if seen == expected:
                    return
                if not expected.startswith(seen) or guest.poll() is not None:
                    break
                time.sleep(0.02)
            reason = FAILURES.get(seen[-1:], "timeout or unexpected guest state")
            raise RuntimeError(f"{machine}: {reason}; expected {expected!r}, got {seen!r}")

        try:
            expect(b"R")
            guest.stdin.write(b"sendkey a\n")
            guest.stdin.flush()
            expect(b"RP")
            print(f"{machine}: PASS (firmware I/O, idle, repeated protected-mode returns)")
        finally:
            if guest.poll() is None:
                guest.terminate()
                try:
                    guest.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    guest.kill()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="sample-os-bios-test-") as tmp:
        directory = Path(tmp)
        build(directory)
        for chipset in ("pc", "q35"):
            check(directory, chipset)
