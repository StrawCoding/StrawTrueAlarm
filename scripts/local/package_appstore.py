#!/usr/bin/env python3
"""xtool .ipa -> App Store distribution .ipa (metadata, asset catalog, signing).
usage: package_appstore.py <build-number> [version]   (run through build_appstore.sh)
"""
import os, plistlib, shutil, subprocess, sys, zipfile
from pathlib import Path
from asc import signing_dir

base = Path(os.environ.get("STA_WORK", "/tmp/sta-appstore")); keys = signing_dir()
RCODESIGN = os.environ.get("RCODESIGN", "rcodesign")
KEY = keys / os.environ.get("STA_DIST_KEY", "distribution.key")
BUILD, VERSION = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "1.0"
work = base / "sign"; shutil.rmtree(work, ignore_errors=True); work.mkdir(parents=True)
zipfile.ZipFile(base / "proj/xtool/StrawTrueAlarm.ipa").extractall(work)
app = work / "Payload/StrawTrueAlarm.app"; appex = app / "PlugIns/StrawAlarmActivity.appex"

# Asset catalog from xtool 2's actool emulation
car = base / "car"
for f in car.iterdir():
    if f.name == "Assets.car" or f.suffix == ".png": shutil.copy(f, app / f.name)
(app / "AppIcon.png").unlink(missing_ok=True)
partial = plistlib.loads((car / "partial.plist").read_bytes())

# xtool 2 already writes the DT* keys for the SDK it used
for bundle in (app, appex):
    p = bundle / "Info.plist"; d = plistlib.loads(p.read_bytes())
    d.update(CFBundleShortVersionString=VERSION, CFBundleVersion=BUILD, UIRequiredDeviceCapabilities=["arm64"], UIDeviceFamily=[1])
    if bundle == app:
        d.pop("CFBundleIconFiles", None); d.pop("CFBundleIconFile", None); d.update(partial)
        d.update(CFBundlePackageType="APPL", LSRequiresIPhoneOS=True, ITSAppUsesNonExemptEncryption=False)
    else:
        d.update(CFBundlePackageType="XPC!", MinimumOSVersion="26.1")
    p.write_bytes(plistlib.dumps(d, fmt=plistlib.FMT_BINARY))
    shutil.rmtree(bundle / "_CodeSignature", ignore_errors=True)

# UserDefaults is a "required reason" API
(app / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps({
    "NSPrivacyTracking": False, "NSPrivacyTrackingDomains": [], "NSPrivacyCollectedDataTypes": [],
    "NSPrivacyAccessedAPITypes": [{"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
                                   "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]}]}))

ents = []
for bundle, prof, scope in [(app, "StrawTrueAlarm_AppStore", ""), (appex, "StrawAlarmActivity_AppStore", "PlugIns/StrawAlarmActivity.appex:")]:
    raw = (keys / f"{prof}.mobileprovision").read_bytes(); (bundle / "embedded.mobileprovision").write_bytes(raw)
    pl = plistlib.loads(raw[raw.index(b"<?xml"):raw.index(b"</plist>") + 8])["Entitlements"]
    # keep only what the app uses; the profile carries wildcards for the rest
    keep = ("application-identifier", "com.apple.developer.team-identifier", "get-task-allow", "beta-reports-active")
    icloud = "com.apple.developer.ubiquity-kvstore-identifier" in pl and scope == ""
    pl = {k: v for k, v in pl.items() if k in keep}
    if icloud:
        pl["com.apple.developer.ubiquity-kvstore-identifier"] = f"{pl['com.apple.developer.team-identifier']}.xyz.wastebase.StrawTrueAlarm"
    f = work / f"{prof}.entitlements"; f.write_bytes(plistlib.dumps(pl))
    ents += ["--entitlements-xml-file", f"{scope}{f}"]
    print(prof, sorted(pl))
# certificate: the one embedded in the profile that matches the private key
pub = subprocess.run(["openssl", "pkey", "-in", str(KEY), "-pubout"], check=True, capture_output=True).stdout
raw = (keys / "StrawTrueAlarm_AppStore.mobileprovision").read_bytes()
cert = None
for der in plistlib.loads(raw[raw.index(b"<?xml"):raw.index(b"</plist>") + 8])["DeveloperCertificates"]:
    pem = subprocess.run(["openssl", "x509", "-inform", "der"], input=der, check=True, capture_output=True).stdout
    if subprocess.run(["openssl", "x509", "-noout", "-pubkey"], input=pem, check=True, capture_output=True).stdout == pub:
        cert = work / "cert.pem"; cert.write_bytes(pem)
if cert is None:
    raise SystemExit(f"{KEY} does not match any certificate in the profile")
subprocess.run([RCODESIGN, "sign", "--pem-file", str(KEY), "--pem-file", str(cert), *ents, str(app)], check=True)
out = base / f"StrawTrueAlarm-{VERSION}-{BUILD}-appstore.ipa"; out.unlink(missing_ok=True)
subprocess.run(["zip", "-qry", str(out), "Payload"], cwd=work, check=True)
print(out, out.stat().st_size)
