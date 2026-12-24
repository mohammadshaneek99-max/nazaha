#!/usr/bin/env python3
"""
Checks what a built Android variant declares, from its merged manifest.
  play: nothing Google Play restricts or wants a declaration for, beyond the one foreground service.
  full: the lock components are still there.
Usage (after `flutter build ... --flavor <variant>`):  python3 tool/check_android_variant.py play|full
"""
import glob
import os
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANDROID = "{http://schemas.android.com/apk/res/android}"
PREFIX = "android.permission."

# Google Play requires this target for new apps since 31 Aug 2026.
MIN_TARGET_SDK = 36

RESTRICTED_PERMISSIONS = {
    "SYSTEM_ALERT_WINDOW",
    "ACCESS_NOTIFICATION_POLICY",
    "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
    "QUERY_ALL_PACKAGES",
    "SCHEDULE_EXACT_ALARM",
    "USE_EXACT_ALARM",
    "USE_FULL_SCREEN_INTENT",
    "REQUEST_INSTALL_PACKAGES",
    "MANAGE_EXTERNAL_STORAGE",
    "ACCESS_BACKGROUND_LOCATION",
    "PACKAGE_USAGE_STATS",
}
ALLOWED_FOREGROUND = {"FOREGROUND_SERVICE", "FOREGROUND_SERVICE_SPECIAL_USE"}
LOCK_BINDINGS = {
    "BIND_ACCESSIBILITY_SERVICE",
    "BIND_VPN_SERVICE",
    "BIND_DEVICE_ADMIN",
    "BIND_SCREENING_SERVICE",
}
RESTRICTED_BINDINGS = LOCK_BINDINGS | {"BIND_NOTIFICATION_LISTENER_SERVICE"}


def short(name):
    return name[len(PREFIX):] if name.startswith(PREFIX) else name


def merged_manifest(variant):
    pattern = os.path.join(ROOT, "build", "app", "intermediates", "merged_manifests", f"{variant}Release", "**", "AndroidManifest.xml")
    found = glob.glob(pattern, recursive=True)
    if len(found) != 1:
        raise SystemExit(f"expected one merged manifest for {variant}Release, found {len(found)}: build the variant first")
    return found[0]


def main(variant):
    root = ET.parse(merged_manifest(variant)).getroot()
    permissions = sorted({short(e.get(ANDROID + "name", "")) for e in root.iter()
                          if e.tag in ("uses-permission", "uses-permission-sdk-23")})
    app = root.find("application")
    bindings = sorted({short(e.get(ANDROID + "permission", "")) for e in app if e.get(ANDROID + "permission")})
    target = int(root.find("uses-sdk").get(ANDROID + "targetSdkVersion"))

    print(f"{variant}: targetSdk {target}")
    print("permissions:", ", ".join(permissions))
    print("component bindings:", ", ".join(bindings) or "none")

    problems = []
    declared = {e.get(ANDROID + "name"): e.get(ANDROID + "value") for e in app.iter("meta-data")}
    if declared.get("isMonitoringTool") != "other":
        problems.append("isMonitoringTool is not declared as other")
    if variant == "play":
        if target < MIN_TARGET_SDK:
            problems.append(f"targetSdk {target} is below {MIN_TARGET_SDK}")
        problems += [f"restricted permission {p}" for p in permissions if p in RESTRICTED_PERMISSIONS]
        problems += [f"undeclared foreground service type {p}" for p in permissions
                     if p.startswith("FOREGROUND_SERVICE") and p not in ALLOWED_FOREGROUND]
        problems += [f"restricted component {b}" for b in bindings if b in RESTRICTED_BINDINGS]
    else:
        problems += [f"missing lock component {b}" for b in sorted(LOCK_BINDINGS) if b not in bindings]
    for problem in problems:
        print(f"::error::{variant}: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("play", "full"):
        raise SystemExit(__doc__)
    sys.exit(main(sys.argv[1]))
