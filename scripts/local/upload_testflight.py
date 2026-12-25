#!/usr/bin/env python3
"""Upload a signed .ipa through the App Store Connect upload API and wait for processing.
usage: upload_testflight.py <ipa> <build-number> [version]
"""
import sys, time, urllib.request
from pathlib import Path
from asc import APP_ID, call

ipa, build = Path(sys.argv[1]), sys.argv[2]
version = sys.argv[3] if len(sys.argv) > 3 else "1.0"
data = ipa.read_bytes()

upload = call("POST", "/v1/buildUploads", {"data": {"type": "buildUploads",
    "attributes": {"cfBundleShortVersionString": version, "cfBundleVersion": build, "platform": "IOS"},
    "relationships": {"app": {"data": {"type": "apps", "id": APP_ID}}}}})["data"]["id"]
item = call("POST", "/v1/buildUploadFiles", {"data": {"type": "buildUploadFiles",
    "attributes": {"assetType": "ASSET", "fileName": ipa.name, "fileSize": len(data), "uti": "com.apple.ipa"},
    "relationships": {"buildUpload": {"data": {"type": "buildUploads", "id": upload}}}}})["data"]
for op in item["attributes"]["uploadOperations"]:
    request = urllib.request.Request(op["url"], data=data[op["offset"]:op["offset"] + op["length"]],
        method=op["method"], headers={h["name"]: h["value"] for h in op["requestHeaders"]})
    with urllib.request.urlopen(request, timeout=300) as response:
        print("part", op["offset"], response.status)
call("PATCH", f"/v1/buildUploadFiles/{item['id']}", {"data": {"type": "buildUploadFiles", "id": item["id"],
    "attributes": {"uploaded": True}}})
print("uploaded", upload)

for _ in range(80):
    state = call("GET", f"/v1/buildUploads/{upload}")["data"]["attributes"]["state"]
    if state["state"] == "FAILED":
        raise SystemExit(f"rejected: {state['errors']}")
    builds = call("GET", f"/v1/builds?filter[app]={APP_ID}&filter[version]={build}")["data"]
    if builds and builds[0]["attributes"]["processingState"] != "PROCESSING":
        print("build", build, builds[0]["attributes"]["processingState"])
        break
    time.sleep(20)
else:
    print("still processing; check App Store Connect")
