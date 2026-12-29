#!/usr/bin/env python3
"""Boot the actual floppy under SeaBIOS, type through PS/2, read the VGA page."""
import argparse
import json
from pathlib import Path
import re
import select
import subprocess
import tempfile
import time


class Monitor:
    def __init__(self, proc, temp):
        self.proc = proc
        self.vram = temp / "vga.bin"
        assert "QMP" in self.read()
        self.command("qmp_capabilities")

    def read(self):
        if not select.select([self.proc.stdout], [], [], 5)[0]:
            raise RuntimeError("QEMU monitor timed out")
        line = self.proc.stdout.readline()
        if not line:
            raise RuntimeError("QEMU exited before replying")
        return json.loads(line)

    def command(self, name, **args):
        self.proc.stdin.write((json.dumps({"execute": name, "arguments": args}) + "\n").encode())
        self.proc.stdin.flush()
        while True:
            reply = self.read()
            if "return" in reply:
                return reply["return"]
            if "error" in reply:
                raise RuntimeError(f"{name}: {reply['error']}")

    def screen(self):
        self.command("pmemsave", val=0xb8000, size=4000, filename=str(self.vram))
        cells = self.vram.read_bytes()[::2].decode("cp437")
        return "\n".join(cells[i:i + 80].rstrip() for i in range(0, len(cells), 80))

    def expect(self, pattern, timeout=5):
        until = time.monotonic() + timeout
        while time.monotonic() < until:
            text = self.screen()
            match = re.search(pattern, text)
            if match:
                return match
            time.sleep(0.03)
        raise AssertionError(f"did not see /{pattern}/ on VGA page:\n{text}")

    def type(self, text):
        for ch in text:
            qcode = {" ": "spc", "\n": "ret", "\b": "backspace"}.get(ch, ch)
            self.command("send-key", keys=[{"type": "qcode", "data": qcode}],
                         **{"hold-time": 10})
            time.sleep(0.045)


def exercise(qmp, screenshot):
    qmp.expect(r"sample-os BIOS shell\. Type help\.\nos>")
    qmp.type("help\n")
    qmp.expect(r"echo TEXT +print text[\s\S]*tasks +show background job progress\nos>")
    qmp.type("echo hellx\bo\n")
    qmp.expect(r"os> echo hello\nhello\nos>")
    qmp.type("ticks\n")
    start = int(qmp.expect(r"BIOS ticks: (\d+)\nos>").group(1))
    qmp.type("demo\n")
    qmp.expect(r"Background job queued\.\nos>")
    # No keyboard IRQ while time passes: the PIT wakes the BIOS idle path.
    time.sleep(0.8)
    qmp.type("tasks\n")
    qmp.expect(r"background: 8/8\nos>")
    qmp.type("ticks\n")
    qmp.expect(r"background: 8/8\nos> ticks\nBIOS ticks: \d+\nos>")
    end = int(re.findall(r"BIOS ticks: (\d+)", qmp.screen())[-1])
    assert start != end, f"firmware clock did not advance: {start} -> {end}"
    if screenshot:
        qmp.command("screendump", filename=str(screenshot.resolve()), format="png")
    print(f"QEMU: PS/2 input, backspace, VGA output, two BIOS tick reads "
          f"({start} -> {end}), idle wakeup and 8/8 background steps passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("--qemu", default="qemu-system-i386")
    parser.add_argument("--screenshot", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="sample-os-") as tmp:
        temp = Path(tmp)
        proc = subprocess.Popen([
            args.qemu, "-accel", "tcg", "-display", "none", "-serial", "none",
            "-monitor", "none", "-nic", "none", "-no-reboot",
            "-drive", f"file={args.image.resolve()},if=floppy,format=raw,readonly=on",
            "-boot", "order=a", "-qmp", "stdio",
        ], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
        try:
            monitor = Monitor(proc, temp)
            exercise(monitor, args.screenshot)
            monitor.command("quit")
        finally:
            try:
                proc.wait(timeout=1)
            except subprocess.TimeoutExpired:
                proc.terminate()
                proc.wait(timeout=5)


if __name__ == "__main__":
    main()
