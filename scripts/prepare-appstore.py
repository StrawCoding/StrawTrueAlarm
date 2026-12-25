#!/usr/bin/env python3
"""Strip the YouTube / online-audio import from the tree before an App Store build.

App Review guideline 5.2.3 rejects apps that download third-party media such as
YouTube. The sideload build (build-ipa) keeps the feature; only release-signed
runs this. It edits the checkout in place, so run it on a CI or throwaway copy.
"""
from pathlib import Path
import re
import shutil


def sub(path: str, old: str, new: str) -> None:
    text = Path(path).read_text(encoding="utf-8")
    if text.count(old) != 1:
        raise SystemExit(f"{path}: expected exactly one match for {old!r}, found {text.count(old)}")
    Path(path).write_text(text.replace(old, new), encoding="utf-8")


# iPhone only: the UI is portrait-only and there are no iPad screenshots
sub("project.yml", "        PRODUCT_BUNDLE_IDENTIFIER: xyz.wastebase.StrawTrueAlarm\n",
    "        PRODUCT_BUNDLE_IDENTIFIER: xyz.wastebase.StrawTrueAlarm\n        TARGETED_DEVICE_FAMILY: \"1\"\n        SWIFT_ACTIVE_COMPILATION_CONDITIONS: \"$(inherited) APPSTORE\"\n        CODE_SIGN_ENTITLEMENTS: App/AppStore.entitlements\n")
Path("App/AppStore.entitlements").write_text('''<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>com.apple.developer.ubiquity-kvstore-identifier</key><string>$(TeamIdentifierPrefix)$(CFBundleIdentifier)</string>
</dict></plist>
''', encoding="utf-8")

# Keep the released icon: rendering design/AppIcon.svg differs between ImageMagick builds
shutil.copy("design/AppIcon-1024.png", "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")

# Dependency and its licence notice
sub("project.yml", "  YouTubeKit:\n    url: https://github.com/alexeichhorn/YouTubeKit.git\n    exactVersion: 0.4.12\n", "")
sub("project.yml", "      - package: YouTubeKit\n        product: YouTubeKit\n", "")
shutil.rmtree("App/ThirdPartyNotices")

# Import screen, its URL helper and the entry point in the tone picker
Path("App/OnlineSoundImportView.swift").unlink()
Path("Sources/StrawTrueAlarmCore/OnlineSoundSource.swift").unlink()
sub("App/TonePickerView.swift", '                Button("youtube_import", systemImage: "link") { stop(); importingURL = true }\n', "")
sub("App/TonePickerView.swift", "    @State private var importingURL = false\n", "")
picker = Path("App/TonePickerView.swift")
text, n = re.subn(r"        \.sheet\(isPresented: \$importingURL\) \{\n.*?\n        \}\n(?=        \.fileImporter)",
                  "", picker.read_text(encoding="utf-8"), flags=re.S)
if n != 1:
    raise SystemExit("TonePickerView: online import sheet not found")
picker.write_text(text, encoding="utf-8")

# Localised strings that mention YouTube
for strings in Path("App").glob("*.lproj/Localizable.strings"):
    lines = strings.read_text(encoding="utf-8").splitlines(keepends=True)
    strings.write_text("".join(l for l in lines if "youtube" not in l.lower()), encoding="utf-8")

# Fail the build if anything still refers to it
left = [str(p) for root in ("App", "Sources", "AlarmActivity") for p in Path(root).rglob("*")
        if p.suffix in {".swift", ".strings"} and re.search(r"youtube|OnlineSound(Source|ImportView)", p.read_text(encoding="utf-8"), re.I)]
if left or "youtube" in Path("project.yml").read_text(encoding="utf-8").lower():
    raise SystemExit(f"YouTube references remain: {left or 'project.yml'}")
print("App Store tree prepared: online audio import removed")
