import math
import os
import re
import statistics
import struct
import subprocess
import sys
import time
from pathlib import Path

output = Path(sys.argv[1] if len(sys.argv) > 1 else "build/shots")
output.mkdir(parents=True, exist_ok=True)
sdk = Path(os.getenv("ANDROID_HOME", Path.home() / "Library/Android/sdk"))
device = os.getenv("ANDROID_SERIAL", "emulator-5554")
package = "org.telegram.loom.android"
activity = package + "/org.telegram.loom.android.LoomActivity"


def adb(*args):
    return subprocess.check_output([sdk / "platform-tools/adb", "-s", device, *args])


def shell(*args):
    return adb("shell", *args).decode().strip()


def logs(pid):
    return adb("logcat", "-d", "--pid=" + pid, "-s", "LoomAndroid:I").decode()


def body():
    raw = adb("exec-out", "screencap")
    width, height, fmt = struct.unpack_from("<III", raw)
    if (width, height) != (1080, 2400) or fmt not in (1, 2):
        raise RuntimeError("Expected Pixel 8 portrait RGBA or RGBX")
    pixels = memoryview(raw)[-width * height * 4:]
    return b"".join(pixels[row * width * 4:(row * width + 1020) * 4] for row in range(450, 2150))


def shot(name):
    png = adb("exec-out", "screencap", "-p")
    if not png.startswith(b"\x89PNG") or package not in shell("dumpsys", "window").split("mCurrentFocus=")[-1].splitlines()[0]:
        raise RuntimeError("LoomAndroid is not in the foreground")
    (output / (name + ".png")).write_bytes(png)


if adb("emu", "avd", "name").splitlines()[0] != b"tgandroid":
    raise RuntimeError("Select tgandroid via ANDROID_SERIAL")
if "1080x2400" not in shell("wm", "size") or "420" not in shell("wm", "density"):
    raise RuntimeError("Expected the Pixel 8 display profile")

startup, present = [], []
for _ in range(5):
    launch = shell("am", "start", "-S", "-W", "-n", activity)
    if "LaunchState: COLD" not in launch:
        raise RuntimeError(launch)
    startup.append(int(re.search(r"TotalTime: (\d+)", launch)[1]))
    pid = shell("pidof", package)
    for _ in range(80):
        match = re.search(r"first_present_us=(\d+)", logs(pid))
        if match:
            present.append(int(match[1]) / 1000)
            break
        time.sleep(0.1)
    else:
        raise RuntimeError(logs(pid))
    time.sleep(0.45)

shot("settings")
initial = body()
before = logs(pid).count("frame_us=")
for y1, y2 in [(1850, 850), (850, 1850), (1850, 850)]:
    shell("input", "swipe", "520", str(y1), "520", str(y2), "650")
    time.sleep(0.35)
trace = logs(pid)
samples = sorted(int(v) / 1000 for v in re.findall(r"frame_us=(\d+)", trace)[before:])
if len(samples) < 10:
    raise RuntimeError("Too few swipe frames")
shot("scrolled")
scrolled = body()
if scrolled == initial:
    raise RuntimeError("Swiping did not move the settings list")
shell("input", "tap", "360", "300")
time.sleep(0.45)
shot("search")
if body() == scrolled:
    raise RuntimeError("Tapping Search did not change the screen")
shell("input", "keyevent", "BACK")
time.sleep(0.4)
if shell("pidof", package) != pid or "tap " not in logs(pid) or body() != scrolled:
    raise RuntimeError("Input failed")
shell("input", "keyevent", "HOME")
time.sleep(0.6)
shell("am", "start", "-W", "-n", activity)
time.sleep(0.6)
if shell("pidof", package) != pid or logs(pid).count("first_present_us=") != 1 or body() != scrolled:
    raise RuntimeError("Resume restarted the app")
(output / "frames.log").write_text(logs(pid))
summary = (
    f"Cold am start -W TotalTime (ms) {startup}, median {statistics.median(startup)}\n"
    f"android_main to first queue.present return (ms) {present}, median {statistics.median(present)}\n"
    f"Swipe frames {len(samples)}, layout through queue.present return (ms) "
    f"median {statistics.median(samples):.3f}, p95 {samples[math.ceil(len(samples) * .95) - 1]:.3f}\n"
)
(output / "timings.txt").write_text(summary)
print(summary)
