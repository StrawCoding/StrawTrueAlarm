"""Turn a StrawTrueAlarm checkout (XcodeGen layout) into an xtool SwiftPM project.
usage: make_xtool_project.py <checkout> <outdir>   (checkout must already have tones generated)
"""
import plistlib, shutil, sys
from pathlib import Path
import yaml

src, out = Path(sys.argv[1]), Path(sys.argv[2])
spec = yaml.safe_load((src / "project.yml").read_text())
for name, origin in [("StrawTrueAlarm", "App"), ("StrawAlarmActivity", "AlarmActivity")]:
    for f in (src / origin).rglob("*.swift"):
        dst = out / "Sources" / name / f.relative_to(src / origin)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(f, dst)
shutil.copytree(src / "Sources/StrawTrueAlarmCore", out / "Sources/StrawTrueAlarmCore", dirs_exist_ok=True)

# Xcode gives the extension its own 26.1 deployment target; SwiftPM has one per package.
ext = out / "Sources/StrawAlarmActivity/StrawAlarmActivity.swift"
code = ext.read_text()
for old, new in [
    ("var body: some Widget { StrawAlarmActivity() }",
     "var body: some Widget { if #available(iOS 26.1, *) { StrawAlarmActivity() } }"),
    ("struct StrawAlarmActivity: Widget {", "@available(iOS 26.1, *)\nstruct StrawAlarmActivity: Widget {"),
]:
    assert code.count(old) == 1, old
    code = code.replace(old, new)
ext.write_text(code)

def resources(origin):
    found = sorted((src / origin).glob("*.lproj")) + sorted((src / origin).rglob("*.wav"))
    rels = []
    for p in found:
        dst = out / "Resources" / origin / p.name
        dst.parent.mkdir(parents=True, exist_ok=True)
        (shutil.copytree(p, dst, dirs_exist_ok=True) if p.is_dir() else shutil.copy(p, dst))
        rels.append(f"Resources/{origin}/{p.name}")
    return rels

def info(target):
    props = dict(spec["targets"][target]["info"]["properties"])
    if target == "StrawAlarmActivity":
        props["MinimumOSVersion"] = "26.1"
    else:
        # no actool on Linux: point iOS at the loose PNG that iconPath copies
        props["CFBundleIconFiles"] = ["AppIcon"]
    (out / f"{target}-Info.plist").write_bytes(plistlib.dumps(props))
    return f"{target}-Info.plist"

icons = sorted((src / "App/Assets.xcassets/AppIcon.appiconset").glob("*.png"))
shutil.copy(icons[0], out / "AppIcon.png")
(out / "xtool.yml").write_text(yaml.safe_dump({
    "version": 1,
    "bundleID": "xyz.wastebase.StrawTrueAlarm",
    "product": "StrawTrueAlarm",
    "infoPath": info("StrawTrueAlarm"),
    "iconPath": "AppIcon.png",
    "resources": resources("App"),
    "extensions": [{
        "product": "StrawAlarmActivity",
        "bundleID": "xyz.wastebase.StrawTrueAlarm.AlarmActivity",
        "infoPath": info("StrawAlarmActivity"),
        "resources": resources("AlarmActivity"),
    }],
}, sort_keys=False))
youtube = "YouTubeKit" in (spec.get("packages") or {})
(out / "Package.swift").write_text('''// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrawTrueAlarm",
    defaultLocalization: "zh-Hant",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "StrawTrueAlarm", targets: ["StrawTrueAlarm"]),
        .library(name: "StrawAlarmActivity", targets: ["StrawAlarmActivity"]),
    ],
__DEPS__
    targets: [
        .target(name: "StrawTrueAlarmCore"),
        .target(name: "StrawTrueAlarm",
                __APPDEPS__
                __FLAGS__
                linkerSettings: [.unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "AlarmKit"])]),
        .target(name: "StrawAlarmActivity", dependencies: ["StrawTrueAlarmCore"],
                linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]),
    ],
    swiftLanguageModes: [.v5]
)
'''.replace("__FLAGS__", "" if youtube else 'swiftSettings: [.define("APPSTORE")],').replace("__DEPS__", '    dependencies: [.package(url: "https://github.com/alexeichhorn/YouTubeKit.git", exact: "0.4.12")],' if youtube else "")
   .replace("__APPDEPS__", 'dependencies: ["StrawTrueAlarmCore"' + (', .product(name: "YouTubeKit", package: "YouTubeKit")' if youtube else "") + '],'))
print("project written to", out)
