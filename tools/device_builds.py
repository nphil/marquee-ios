#!/usr/bin/env python3
"""What a build needs that goes straight onto the owner's own iPhone, without TestFlight.

  python3 tools/device_builds.py KEYHOLDER OUT      the request for the certificate (PEM) comes in CERTIFICATE_REQUEST

Asks Apple for a distribution certificate for that request, unless there is one for the same key, and makes a profile for
the app that allows the iPhones registered with the team. All of it leaves the run only encrypted
for the certificate KEYHOLDER (openssl cms): anyone can read this repository's runs. The private key never comes here.
"""
import base64
import json
import os
import pathlib
import subprocess
import sys

from apple import BUNDLE, call


def public_key(command: list[str], data: bytes) -> bytes:
    return subprocess.run(["openssl", *command, "-noout", "-pubkey"], input=data, capture_output=True, check=True).stdout


def certificate(request: str) -> dict:
    """Apple's record of the certificate for this key."""
    wanted = public_key(["req"], request.encode())
    for item in call("certificates", limit="200")["data"]:
        content = item["attributes"].get("certificateContent")
        if content and public_key(["x509", "-inform", "DER"], base64.b64decode(content)) == wanted:
            print("certificate: there already")
            return item
    print("certificate: new")
    return call("certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": request}}})["data"]


def profile(bundle: str, signer: str, devices: list[str]) -> str:
    name = f"{bundle} device"
    app = next(item["id"] for item in call("bundleIds", **{"filter[identifier]": bundle})["data"]
               if item["attributes"]["identifier"] == bundle)
    for old in call("profiles", **{"filter[name]": name})["data"]:
        if old["attributes"]["name"] == name:
            call(f"profiles/{old['id']}", method="DELETE")
    return call("profiles", {"data": {
        "type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_ADHOC"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": app}},
                          "certificates": {"data": [{"type": "certificates", "id": signer}]},
                          "devices": {"data": [{"type": "devices", "id": device} for device in devices]}}}
                          })["data"]["attributes"]["profileContent"]


def main() -> None:
    keyholder, out = sys.argv[1:]
    devices = [item for item in call("devices", limit="200")["data"]
               if item["attributes"]["deviceClass"] == "IPHONE" and item["attributes"]["status"] == "ENABLED"]
    print("iPhones registered:", len(devices))
    mine = certificate(os.environ["CERTIFICATE_REQUEST"])
    made = {"certificate": mine["attributes"]["certificateContent"], "devices": [item["attributes"] for item in devices],
            "profiles": {BUNDLE: profile(BUNDLE, mine["id"], [item["id"] for item in devices])} if devices else {}}
    subprocess.run(["openssl", "cms", "-encrypt", "-aes256", "-binary", "-outform", "DER", "-out", out, keyholder],
                   input=json.dumps(made).encode(), check=True)
    print(f"{pathlib.Path(out).stat().st_size} bytes")


main()
