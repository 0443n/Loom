import array
import os
import pathlib
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

PROFILE = """[Groups/0]
Name=Default
Default Layout=us
DefaultIM=mozc
[Groups/0/Items/0]
Name=keyboard-us
[Groups/0/Items/1]
Name=mozc
[GroupOrder]
0=Default
"""
KEYS = {"enter": "Return", "space": "space", "escape": "Escape", "tab": "Tab", "backspace": "BackSpace", "left": "Left", "right": "Right"}


class Wayland:
    def __init__(self, path):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.connect(path)
        self.last = 1
        self.globals = {}
        registry = self.make(1, 1)
        self.roundtrip()

        def bind(name):
            number, version = self.globals[name]
            raw = name.encode() + b"\0"
            raw += b"\0" * (-len(raw) % 4)
            self.last += 1
            self.send(registry, 0, struct.pack("=II", number, len(name) + 1) + raw + struct.pack("=II", 1, self.last))
            return self.last

        seat = bind("wl_seat")
        self.pointer = self.make(bind("zwlr_virtual_pointer_manager_v1"), 0, struct.pack("=I", seat))
        self.keyboard = self.make(bind("zwp_virtual_keyboard_manager_v1"), 0, struct.pack("=I", seat))
        self.symbols = ["Control_L", *KEYS.values(), *"abcdefghijklmnopqrstuvwxyz", "U0301", "U1F600"]
        codes = "".join(f"<K{i}> = {i + 9};" for i in range(len(self.symbols)))
        keys = "".join(f"key <K{i}> {{[ {name} ]}};" for i, name in enumerate(self.symbols))
        keymap = (f'xkb_keymap {{ xkb_keycodes "k" {{ minimum = 8; maximum = 255; {codes} }}; xkb_types "k" {{ include "complete" }}; '
                  f'xkb_compatibility "k" {{ include "complete" }}; xkb_symbols "k" {{ {keys} modifier_map Control {{ <K0> }}; }}; }};').encode() + b"\0"
        with tempfile.TemporaryFile() as file:
            file.write(keymap)
            file.flush()
            self.send(self.keyboard, 0, struct.pack("=II", 1, len(keymap)), file.fileno())
        self.roundtrip()

    def send(self, target, opcode, body=b"", fd=None):
        extra = [] if fd is None else [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))]
        self.socket.sendmsg([struct.pack("=II", target, (len(body) + 8) << 16 | opcode) + body], extra)

    def make(self, target, opcode, before=b""):
        self.last += 1
        self.send(target, opcode, before + struct.pack("=I", self.last))
        return self.last

    def read(self, size):
        data = b""
        while len(data) < size:
            part = self.socket.recv(size - len(data))
            if not part:
                raise SystemExit("the compositor closed the connection")
            data += part
        return data

    def roundtrip(self):
        done = self.make(1, 0)
        while True:
            target, word = struct.unpack("=II", self.read(8))
            body = self.read((word >> 16) - 8)
            if target == done:
                return
            if target == 1 and word & 0xffff == 0:
                raise SystemExit(f"Wayland error: {body[12:]}")
            if target == 2:
                number, size = struct.unpack("=II", body[:8])
                name = body[8:8 + size - 1].decode()
                self.globals.setdefault(name, (number, 1))

    def now(self):
        return int(time.monotonic() * 1000) & 0xffffffff

    def press(self, symbol, control=False):
        code = self.symbols.index(symbol) + 1
        if control:
            self.send(self.keyboard, 1, struct.pack("=III", self.now(), 1, 1))
            self.send(self.keyboard, 2, struct.pack("=IIII", 4, 0, 0, 0))
        for state in (1, 0):
            self.send(self.keyboard, 1, struct.pack("=III", self.now(), code, state))
        if control:
            self.send(self.keyboard, 1, struct.pack("=III", self.now(), 1, 0))
            self.send(self.keyboard, 2, struct.pack("=IIII", 0, 0, 0, 0))
        self.roundtrip()

    def click(self, x, y, width, height):
        self.send(self.pointer, 1, struct.pack("=IIIII", self.now(), round(x), round(y), round(width), round(height)))
        self.send(self.pointer, 4)
        self.roundtrip()
        time.sleep(0.1)
        for state in (1, 0):
            self.send(self.pointer, 2, struct.pack("=III", self.now(), 0x110, state))
            self.send(self.pointer, 4)
        self.roundtrip()


def wait(ready, what):
    for _ in range(150):
        if ready():
            return
        time.sleep(0.1)
    raise SystemExit(f"timed out: {what}")


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: linux.py LoomDesktop-folder scale output-folder")
    if "LOOM_IME_BUS" not in os.environ:
        os.execvpe("dbus-run-session", ["dbus-run-session", "--", sys.executable, *sys.argv], os.environ | {"LOOM_IME_BUS": "1"})
    app, scale, out = pathlib.Path(sys.argv[1]).resolve(), float(sys.argv[2]), pathlib.Path(sys.argv[3]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    work = pathlib.Path(tempfile.mkdtemp())
    runtime = work / "run"
    runtime.mkdir(mode=0o700)
    (work / "fcitx5").mkdir()
    (work / "fcitx5/profile").write_text(PROFILE)
    (work / "sway").write_text(f"output HEADLESS-1 resolution 1280x960 scale {scale}\ndefault_border none\n"
                               'for_window [title=".*"] floating enable, move position 0 0\n')
    env = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_DISPLAY", "SWAYSOCK")}
    env |= {"XDG_RUNTIME_DIR": str(runtime), "XDG_CONFIG_HOME": str(work), "HOME": str(work), "WLR_BACKENDS": "headless", "WLR_RENDERER": "pixman",
            "WLR_LIBINPUT_NO_DEVICES": "1"}
    running = []

    def start(name, *command, **extra):
        with open(out / f"{name}.log", "wb") as log:
            running.append(subprocess.Popen(command, env=env | extra, stdout=log, stderr=log))
        return running[-1]

    def run(*command):
        return subprocess.run(command, env=env, capture_output=True, text=True, check=False).stdout

    try:
        start("sway", "sway", "-c", str(work / "sway"))
        wait(lambda: list(runtime.glob("sway-ipc.*")) and (runtime / "wayland-1").exists(), "sway")
        env |= {"WAYLAND_DISPLAY": "wayland-1", "SWAYSOCK": str(next(runtime.glob("sway-ipc.*")))}
        screen = Wayland(str(runtime / "wayland-1"))
        start("fcitx", "fcitx5", "--disable=xcb,xim,kimpanel")
        owner = ("dbus-send", "--session", "--print-reply", "--dest=org.freedesktop.DBus", "/", "org.freedesktop.DBus.NameHasOwner", "string:org.fcitx.Fcitx5")
        wait(lambda: "true" in run(*owner), "fcitx5")
        trace = open(out / "trace.log", "ab", buffering=0)
        trace.truncate(0)
        loom = subprocess.Popen([app / "LoomDesktop", app / "demo/input.loom", "--verbose", "--size", "420x560"], env=env | {"WAYLAND_DEBUG": "1"},
                                stdout=trace, stderr=trace)
        running.append(loom)
        wait(lambda: "Text input" in run("swaymsg", "-t", "get_tree"), "the window")
        time.sleep(0.7)
        for line in pathlib.Path(__file__).with_name("scenario.txt").read_text().splitlines():
            command, *words = line.split()
            if command == "step":
                trace.write(f"LoomDesktop: step {words[0]}\n".encode())
            elif command == "click":
                screen.click(float(words[0]), float(words[1]), 1280 / scale, 960 / scale)
            elif command == "ime":
                run("fcitx5-remote", "-s", "mozc" if words[0] == "on" else "keyboard-us")
            elif command == "text":
                for letter in words[0]:
                    screen.press(letter)
                    time.sleep(0.08)
            elif command == "key":
                screen.press(KEYS[words[0]])
            elif command == "unicode":
                screen.press("U" + words[0].upper().zfill(4))
            elif command == "ctrl":
                screen.press(words[0], control=True)
            elif command == "shot":
                time.sleep(0.05)
                run("grim", str(out / f"{words[0]}.png"))
            time.sleep(0.25)
        if loom.poll() is not None:
            raise SystemExit(f"LoomDesktop exited with {loom.returncode}")
        peak = next(line for line in pathlib.Path(f"/proc/{loom.pid}/status").read_text().splitlines() if line.startswith("VmHWM"))
        (out / "memory.txt").write_text(peak + "\n")
        print(peak)
    finally:
        for process in reversed(running):
            process.terminate()
        for process in running:
            try:
                process.wait(3)
            except subprocess.TimeoutExpired:
                process.kill()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
