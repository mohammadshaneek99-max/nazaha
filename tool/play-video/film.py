#!/usr/bin/env python3
"""Films the student's side of one exam on an Android emulator, for Google's foreground-service review.

Nothing is drawn or staged: the released app runs against tool/play-video/server.py, and every tap goes
through the screen. Writes out/exam.webm, stills, and out/marks.json with the second each step began."""
import json
import os
import re
import subprocess
import time
import urllib.request
import xml.etree.ElementTree as ET

OUT = os.path.abspath("out")
APP = "jo.nazaha"
marks, t0 = {}, 0.0


def adb(*args, check=True):
    return subprocess.run(["adb", *args], check=check, capture_output=True, text=True).stdout


def shot(name):
    with open(f"{OUT}/{name}.png", "wb") as f:
        f.write(subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True).stdout)


def mark(name):
    marks[name] = round(time.time() - t0, 2)
    print(name, marks[name], flush=True)


def proctor(what):
    with urllib.request.urlopen(f"http://127.0.0.1:8787/_proctor/{what}") as r:
        print("proctor", what, r.read().decode(), flush=True)


def nodes():
    adb("shell", "uiautomator", "dump", "/sdcard/ui.xml", check=False)
    raw = adb("shell", "cat", "/sdcard/ui.xml", check=False)
    found = []
    try:
        for n in ET.fromstring(raw).iter("node"):
            label = " ".join(x for x in (n.get("text"), n.get("content-desc")) if x)
            x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", n.get("bounds")))
            found.append((label, (x1 + x2) // 2, (y1 + y2) // 2, n.get("clickable") == "true"))
    except ET.ParseError:
        pass
    return found


def find(pattern, seconds=30):
    end = time.time() + seconds
    seen = []
    while time.time() < end:
        seen = nodes()
        for label, x, y, _ in seen:
            if re.search(pattern, label):
                return x, y
        time.sleep(0.5)
    print("not found:", pattern, [n for n in seen if n[0]], flush=True)
    return None


def tap(pattern, seconds=30):
    at = find(pattern, seconds)
    if at:
        adb("shell", "input", "tap", str(at[0]), str(at[1]))
    return at is not None


def decline_pinning(name, seconds=20):
    """Answers "No thanks" to Android's pinning question. It belongs to System UI and is missing from the
    window dump, so the button is tapped by place; a tap anywhere else would accept."""
    end = time.time() + seconds
    while time.time() < end:
        if "ScreenPinning" in adb("shell", "dumpsys", "window", "windows"):
            time.sleep(3)
            mark(name)
            adb("shell", "input", "tap", "458", "2299")
            time.sleep(4)
            print("still asking:", "ScreenPinning" in adb("shell", "dumpsys", "window", "windows"), flush=True)
            return
        time.sleep(0.5)
    print(name, "was never asked", flush=True)


def shade():
    w, h = map(int, re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1])
    adb("shell", "input", "swipe", str(w // 2), "5", str(w // 2), str(int(h * 0.7)), "450")


def main():
    global t0
    os.makedirs(OUT, exist_ok=True)
    proctor("open")
    adb("shell", "am", "force-stop", APP)
    adb("shell", "settings", "put", "secure", "immersive_mode_confirmations", "confirmed")
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    adb("emu", "screenrecord", "start", "--time-limit", "175", "--fps", "30", "--bit-rate", "8000000", f"{OUT}/exam.webm")
    t0 = time.time()
    time.sleep(2)
    mark("open")
    adb("shell", "monkey", "-p", APP, "-c", "android.intent.category.LAUNCHER", "1")
    if not tap("كطالب|As a student", 60):
        shot("fail-login")
        raise SystemExit("no sign-in button")
    mark("signed_in")
    for _ in range(4):  # the privacy page, then the code
        time.sleep(3)
        shot(f"after-login-{_}")
        if find("رمز.*(QR|الدخول|الطالب)|يتجدد|Student code|renews", 3):
            break
        tap("موافق|متابعة|فهمت|ابدأ|التالي|Agree|Continue", 3)
    mark("code")
    shot("code")
    time.sleep(3)
    proctor("scan")
    mark("scanned")
    decline_pinning("declined_1")
    proctor("start")
    mark("started")
    decline_pinning("declined_2")
    print("pinned:", re.findall(r"mLockTaskModeState=\S+", adb("shell", "dumpsys", "activity", "activities")), flush=True)
    mark("shade_during")
    shade()  # the exam screen is full screen: the first swipe brings the status bar, the second the shade
    time.sleep(1)
    shade()
    time.sleep(3)
    shot("notification-during")
    print("shade:", [n[0] for n in nodes() if n[0]], flush=True)
    time.sleep(5)
    mark("shade_closed")
    adb("shell", "cmd", "statusbar", "collapse")
    time.sleep(3)
    proctor("end")
    mark("ended")
    time.sleep(8)
    shot("ended")
    mark("shade_after")
    shade()
    time.sleep(3)
    shot("notification-after")
    print("shade:", [n[0] for n in nodes() if n[0]], flush=True)
    time.sleep(4)
    mark("stop")
    adb("emu", "screenrecord", "stop")
    time.sleep(4)


try:
    main()
finally:
    with open(f"{OUT}/marks.json", "w") as f:
        json.dump(marks, f, indent=1)
