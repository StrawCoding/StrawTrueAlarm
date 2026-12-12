#!/usr/bin/env python3
"""Build a SideStore source from the actual IPA metadata, not manually entered version values."""
import datetime
import json
import os
import plistlib
import zipfile
from pathlib import Path

ipa = Path("StrawTrueAlarm-unsigned.ipa")
with zipfile.ZipFile(ipa) as z:
    info = plistlib.loads(z.read("Payload/StrawTrueAlarm.app/Info.plist"))
version = info["CFBundleShortVersionString"]
build = info["CFBundleVersion"]
bundle = info["CFBundleIdentifier"]
assert bundle == "xyz.wastebase.StrawTrueAlarm"
repo = os.environ.get("GITHUB_REPOSITORY", "StrawCoding/StrawTrueAlarm")
root = f"https://github.com/{repo}/releases"
tag_url = f"{root}/download/v{version}"
source = {
    "name": "StrawCoding",
    "identifier": "xyz.wastebase.strawtruealarm.source",
    "sourceURL": f"{root}/latest/download/source.json",
    "apps": [{
        "name": "StrawTrueAlarm",
        "bundleIdentifier": bundle,
        "developerName": "StrawCoding",
        "subtitle": "原生 iOS 鬧鐘與群組管理",
        "localizedDescription": "原生鬧鐘、群組、多選管理、獨立鈴聲與音量。",
        "iconURL": f"{tag_url}/AppIcon.png",
        "tintColor": "FFAA50",
        "versions": [{
            "version": version, "buildVersion": build,
            "date": datetime.datetime.now(datetime.timezone.utc).date().isoformat(),
            "localizedDescription": f"StrawTrueAlarm v{version} (build {build})",
            "downloadURL": f"{tag_url}/{ipa.name}",
            "size": ipa.stat().st_size,
            "minOSVersion": info.get("MinimumOSVersion", "17.0")
        }]
    }],
    "news": []
}
Path("source.json").write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(f"Generated source.json for {bundle} v{version} build {build}")
