#!/usr/bin/env python3
"""
يُشغَّل مرة واحدة بعد:  flutter create --org jo --project-name nazaha --platforms android,ios .
يعدّل الملفات التي يولّدها Flutter (ولا يلمس ملفات نزاهة الموجودة مسبقاً):
  - أندرويد: minSdk 26 + رابط العودة لدخول Microsoft + نسختا play و full + توقيع الإصدار
  - آيفون: iOS 16، آيفون فقط، الأذونات بالعربية والإنجليزية، الاستحقاقات، رابط العودة
الاستخدام:  python tool/setup_native.py
"""
import os
import plistlib
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCHEME = "jo.nazaha"
ok, warn = [], []


def p(*parts):
    return os.path.join(ROOT, *parts)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def write(path, s):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(s)


# ---------------- Android ----------------
VARIANTS = """\
    // nz-variants: `play` only monitors (Google Play), `full` adds the optional lock (src/full).
    flavorDimensions += "distribution"
    productFlavors {
        create("play") { dimension = "distribution" }
        create("full") { dimension = "distribution" }
    }

    // The language picked in the app's menu can differ from the phone's, so Play must install both.
    bundle { language { enableSplit = false } }

    // The upload key never enters the repository: CI passes it through the environment.
    signingConfigs {
        create("upload") {
            storeFile = System.getenv("NZ_KEYSTORE_FILE")?.let { file(it) }
            storePassword = System.getenv("NZ_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("NZ_KEY_ALIAS")
            keyPassword = System.getenv("NZ_KEY_PASSWORD")
        }
    }

"""
DEBUG_SIGNING = 'signingConfig = signingConfigs.getByName("debug")'
RELEASE_SIGNING = 'signingConfig = signingConfigs.getByName(if (System.getenv("NZ_KEYSTORE_FILE") != null) "upload" else "debug")'


def add_variants(s, is_kts):
    """Two builds from one codebase, and release signing with the upload key when CI provides one."""
    if "nz-variants" in s:
        return s
    if not is_kts or s.count("    buildTypes {\n") != 1 or s.count(DEBUG_SIGNING) != 1:
        raise SystemExit("android/app/build.gradle.kts: قالب Flutter تغيّر، حدّث add_variants")
    return s.replace("    buildTypes {\n", VARIANTS + "    buildTypes {\n").replace(DEBUG_SIGNING, RELEASE_SIGNING)


def android():
    kts, groovy = p("android", "app", "build.gradle.kts"), p("android", "app", "build.gradle")
    path = kts if os.path.exists(kts) else groovy
    if not os.path.exists(path):
        warn.append("لم أجد android/app/build.gradle(.kts) — شغّل flutter create أولاً")
        return
    s = read(path)
    is_kts = path.endswith(".kts")
    s2 = re.sub(r"minSdk(Version)?\s*=?\s*flutter\.minSdkVersion", "minSdk = 26" if is_kts else "minSdkVersion 26", s)
    s2 = re.sub(r"minSdk(Version)?\s*=?\s*(1\d|2[0-5])\b", "minSdk = 26" if is_kts else "minSdkVersion 26", s2)
    # Force every plugin onto compileSdk 37; some still declare 31.
    root = p("android", "build.gradle.kts")
    if os.path.exists(root):
        r = read(root)
        if "nz-compileSdk" not in r and "subprojects {" in r:
            snippet = (
                "// nz-compileSdk\n"
                "subprojects {\n"
                "    afterEvaluate {\n"
                "        if (name != \"app\") {\n"
                "            extensions.findByName(\"android\")?.withGroovyBuilder { \"compileSdkVersion\"(37) }\n"
                "        }\n"
                "    }\n"
                "}\n\n"
            )
            r = r.replace("subprojects {", snippet + "subprojects {", 1)
            write(root, r)
    # reactive_ble_mobile requires compileSdk 37 or newer.
    s2 = re.sub(r"compileSdk(Version)?\s*=?\s*(flutter\.compileSdkVersion|\d+)", "compileSdk = 37" if is_kts else "compileSdkVersion 37", s2)
    if "appAuthRedirectScheme" not in s2:
        line = (f'        manifestPlaceholders["appAuthRedirectScheme"] = "{SCHEME}"\n' if is_kts
                else f"        manifestPlaceholders += [appAuthRedirectScheme: '{SCHEME}']\n")
        s2 = re.sub(r"(defaultConfig\s*\{\s*\n)", r"\1" + line, s2, count=1)
    s2 = add_variants(s2, is_kts)
    if s2 != s:
        write(path, s2)
    ok.append("أندرويد: minSdk 26 + appAuthRedirectScheme + play/full + مفتاح الرفع")

    # flutter create adds its own MainActivity under another package path.
    kroot = p("android", "app", "src", "main", "kotlin")
    ours = os.path.join(kroot, "jo", "nazaha", "MainActivity.kt")
    for d, _, files in os.walk(kroot):
        for f in files:
            fp = os.path.join(d, f)
            if f == "MainActivity.kt" and os.path.abspath(fp) != os.path.abspath(ours):
                os.remove(fp)
                warn.append(f"حُذف MainActivity مكرر: {fp}")


# ---------------- iOS ----------------
LANGUAGES = ("ar", "en")
_STRING = re.compile(r'^"([^"]+)"\s*=\s*"(.*)";$')


def strings(lang, table):
    """A table is Runner/<lang>.lproj/<table>, one `"key" = "value";` per line."""
    pairs = {}
    for line in read(p("ios", "Runner", f"{lang}.lproj", table)).splitlines():
        if line.strip():
            m = _STRING.match(line.strip())
            if not m:
                raise SystemExit(f"{lang}.lproj/{table}: سطر غير مفهوم: {line}")
            pairs[m.group(1)] = m.group(2)
    return pairs


def check_same_keys(table):
    if set(strings("en", table)) != set(strings("ar", table)):
        raise SystemExit(f"{table}: مفاتيح العربية والإنجليزية غير متطابقة")


def insert_after(s, anchor, text):
    if s.count(anchor) != 1:
        raise SystemExit(f"project.pbxproj: لم أجد {anchor.strip()}")
    return s.replace(anchor, anchor + text)


def add_resource(s, ref, build, name):
    """Lists an object next to Assets.xcassets in the Runner group and in the Resources build phase."""
    s = insert_after(s, "/* Begin PBXBuildFile section */\n",
                     f"\t\t{build} /* {name} in Resources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};\n")
    s, group = re.subn(r"(\t\t\t\t[0-9A-F]{24} /\* Assets\.xcassets \*/,\n)",
                       rf"\1\t\t\t\t{ref} /* {name} */,\n", s, count=1)
    s, phase = re.subn(r"(\t\t\t\t[0-9A-F]{24} /\* Assets\.xcassets in Resources \*/,\n)",
                       rf"\1\t\t\t\t{build} /* {name} in Resources */,\n", s, count=1)
    if (group, phase) != (1, 1):
        raise SystemExit("project.pbxproj: لم أجد Assets.xcassets")
    return s


def add_privacy_manifest(s):
    """Apple reads PrivacyInfo.xcprivacy from the app bundle, so it goes next to Assets.xcassets."""
    if "PrivacyInfo.xcprivacy" in s:
        return s
    ref, build = "4E5A000000000000000000A1", "4E5A000000000000000000A2"
    s = insert_after(s, "/* Begin PBXFileReference section */\n",
                     f"\t\t{ref} /* PrivacyInfo.xcprivacy */ = {{isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = \"<group>\"; }};\n")
    return add_resource(s, ref, build, "PrivacyInfo.xcprivacy")


# InfoPlist.strings: the permission prompts and the app name. Localizable.strings: the text AppDelegate shows
# outside the app. iOS reads both in the phone's language only from the bundle.
STRING_TABLES = {"InfoPlist.strings": "B", "Localizable.strings": "C"}


def add_strings_table(s, table, series):
    if table in s:
        return s
    group, build = f"4E5A000000000000000000{series}0", f"4E5A000000000000000000{series}1"
    refs = {lang: f"4E5A000000000000000000{series}{n}" for n, lang in enumerate(LANGUAGES, start=2)}
    for lang, ref in refs.items():
        s = insert_after(s, "/* Begin PBXFileReference section */\n",
                         f"\t\t{ref} /* {lang} */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = {lang}; path = {lang}.lproj/{table}; sourceTree = \"<group>\"; }};\n")
    children = "".join(f"\t\t\t\t{ref} /* {lang} */,\n" for lang, ref in refs.items())
    s = insert_after(s, "/* Begin PBXVariantGroup section */\n",
                     f"\t\t{group} /* {table} */ = {{\n\t\t\tisa = PBXVariantGroup;\n\t\t\tchildren = (\n{children}"
                     f"\t\t\t);\n\t\t\tname = {table};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
    return add_resource(s, group, build, table)


def add_known_regions(s):
    regions = re.search(r"\t\t\tknownRegions = \(\n((?:\t\t\t\t\w+,\n)*)", s)
    if not regions:
        raise SystemExit("project.pbxproj: لم أجد knownRegions")
    missing = [lang for lang in LANGUAGES if f"\t{lang},\n" not in regions.group(1)]
    return insert_after(s, "\t\t\tknownRegions = (\n", "".join(f"\t\t\t\t{lang},\n" for lang in missing))


def ios():
    plist_path = p("ios", "Runner", "Info.plist")
    if not os.path.exists(plist_path):
        warn.append("لم أجد ios/Runner/Info.plist")
        return
    with open(plist_path, "rb") as f:
        pl = plistlib.load(f)
    # Arabic is the development language, so Info.plist itself carries the Arabic values.
    pl.update(strings("ar", "InfoPlist.strings"))
    for table in STRING_TABLES:
        check_same_keys(table)
    pl["CFBundleDevelopmentRegion"] = "ar"
    pl["CFBundleLocalizations"] = list(LANGUAGES)
    # The student's phone answers the proctor's Bluetooth reads; the proctor's phone makes them.
    pl["UIBackgroundModes"] = ["bluetooth-central", "bluetooth-peripheral"]
    types = pl.get("CFBundleURLTypes", [])
    if not any(SCHEME in t.get("CFBundleURLSchemes", []) for t in types):
        types.append({"CFBundleURLName": "nazaha-auth", "CFBundleURLSchemes": [SCHEME]})
    pl["CFBundleURLTypes"] = types
    pl["UISupportedInterfaceOrientations"] = ["UIInterfaceOrientationPortrait"]
    # HTTPS only: exempt, so App Store Connect does not ask on every build.
    pl["ITSAppUsesNonExemptEncryption"] = False
    with open(plist_path, "wb") as f:
        plistlib.dump(pl, f)
    ok.append("آيفون: Info.plist (بلوتوث، كاميرا، حركة، خلفية، رابط العودة، العربية والإنجليزية)")

    podfile = p("ios", "Podfile")
    if os.path.exists(podfile):
        s = read(podfile)
        s2 = re.sub(r"^#?\s*platform :ios, '[\d.]+'", "platform :ios, '16.0'", s, flags=re.M)
        if "platform :ios" not in s2:
            s2 = "platform :ios, '16.0'\n" + s2
        # permission_handler denies any permission whose macro is not enabled explicitly.
        if "PERMISSION_BLUETOOTH=1" not in s2 and "flutter_additional_ios_build_settings(target)" in s2:
            s2 = s2.replace(
                "flutter_additional_ios_build_settings(target)",
                "flutter_additional_ios_build_settings(target)\n"
                "    target.build_configurations.each do |config|\n"
                "      config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [\n"
                "        '$(inherited)', 'PERMISSION_BLUETOOTH=1', 'PERMISSION_CAMERA=1', 'PERMISSION_NOTIFICATIONS=1',\n"
                "      ]\n"
                "    end",
                1,
            )
        write(podfile, s2)
        ok.append("آيفون: Podfile iOS 16 + أذونات permission_handler")
    else:
        warn.append("آيفون: Podfile غير موجود بعد — شغّل flutter build ios مرة ثم أعد تشغيل هذا السكربت")

    pbx = p("ios", "Runner.xcodeproj", "project.pbxproj")
    if os.path.exists(pbx):
        s = read(pbx)
        s = re.sub(r"IPHONEOS_DEPLOYMENT_TARGET = [\d.]+;", "IPHONEOS_DEPLOYMENT_TARGET = 16.0;", s)
        if "CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;" not in s:
            s = s.replace(
                f"PRODUCT_BUNDLE_IDENTIFIER = {SCHEME};",
                f"CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {SCHEME};",
            )
        # iPhone only: an iPad-capable build must ship iPad screenshots and is reviewed on an iPad.
        s = s.replace('TARGETED_DEVICE_FAMILY = "1,2";', "TARGETED_DEVICE_FAMILY = 1;")
        if "TARGETED_DEVICE_FAMILY = 1;" not in s:
            raise SystemExit("project.pbxproj: لم أجد TARGETED_DEVICE_FAMILY")
        s = add_privacy_manifest(s)
        for table, series in STRING_TABLES.items():
            s = add_strings_table(s, table, series)
        s = add_known_regions(s)
        write(pbx, s)
        ok.append("آيفون: الهدف 16.0، آيفون فقط، Runner.entitlements، نصوص الأذونات والإشعارات بالعربية والإنجليزية")
    warn.append("آيفون: أضف في Xcode هدف «Device Activity Monitor Extension» باسم NazahaMonitor واستبدل ملفه بـ ios/NazahaMonitor/NazahaMonitor.swift (انظر docs/SETUP.md)")


if __name__ == "__main__":
    android()
    ios()
    for m in ok:
        print("✓", m)
    for m in warn:
        print("!", m)
