#!/usr/bin/env python3
"""app_store.py -> what App Store Connect knows about Marquee: its testers, its newest builds and what Apple said about
the newest uploads. A refused upload never becomes a build: the reason is only there.

Makes the internal group "Family", which gets every build, and puts the account holder in it where that is missing.
With INVITE=true it sends a tester who has not accepted yet the invitation again: one made before the first build
was there never arrives.

Runs in the workflow "App Store Connect", which holds the key: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8. Its output is
public: no names or addresses.
"""
from __future__ import annotations

import base64
import json
import os
import subprocess
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

BUNDLE = "com.nphil.marquee"


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def token() -> str:
    head = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    now = int(time.time())
    body = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    text = ".".join(b64(json.dumps(part).encode()) for part in (head, body))
    with tempfile.NamedTemporaryFile("w") as key:  # readable by this user only
        key.write(os.environ["ASC_KEY_P8"])
        key.flush()
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key.name], input=text.encode(),
                             capture_output=True, check=True).stdout
    # openssl gives SEQUENCE(INTEGER r, INTEGER s); the token wants both as 32 plain bytes.
    size = der[3]
    r, s = der[4:4 + size], der[6 + size:]
    return f"{text}.{b64(b''.join(int.from_bytes(n, "big").to_bytes(32, "big") for n in (r, s)))}"


TOKEN = token()


def call(path: str, body: dict | None = None, method: str | None = None, **query: str) -> dict:
    url = f"https://api.appstoreconnect.apple.com/v1/{path}?{urllib.parse.urlencode(query)}"
    request = urllib.request.Request(url, json.dumps(body).encode() if body else None, method=method, headers={
        "Authorization": f"Bearer {TOKEN}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=60) as answer:
            return json.loads(answer.read() or b"{}")
    except urllib.error.HTTPError as error:
        raise SystemExit(f"{path}: {error.code} {error.read().decode()[:600]}")


apps = call("apps", **{"filter[bundleId]": BUNDLE})["data"]
if not apps:
    raise SystemExit("app entry: missing, the owner creates it in App Store Connect")
app = apps[0]["id"]
print("app entry:", apps[0]["attributes"]["name"])

groups = [group for group in call("betaGroups", **{"filter[app]": app})["data"] if group["attributes"]["isInternalGroup"]]
if not groups:
    groups = [call("betaGroups", {"data": {
        "type": "betaGroups",
        "attributes": {"name": "Family", "isInternalGroup": True, "hasAccessToAllBuilds": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]]
group = groups[0]["id"]
testers = call(f"betaGroups/{group}/betaTesters")["data"]
if testers:
    print("tester:", ", ".join(str(tester["attributes"].get("state")) for tester in testers))
    if os.environ.get("INVITE") == "true":
        for tester in testers:
            if tester["attributes"].get("state") in ("NOT_INVITED", "INVITED"):
                call("betaTesterInvitations", {"data": {"type": "betaTesterInvitations", "relationships": {
                    "app": {"data": {"type": "apps", "id": app}},
                    "betaTester": {"data": {"type": "betaTesters", "id": tester["id"]}}}}})
                print("invitation: sent again")
else:
    owner = call("users", **{"filter[roles]": "ACCOUNT_HOLDER"})["data"][0]["attributes"]
    who = {"email": owner["username"], "firstName": owner["firstName"], "lastName": owner["lastName"]}
    for value in who.values():
        print(f"::add-mask::{value}")  # GitHub hides it in this log from here on
    call("betaTesters", {"data": {
        "type": "betaTesters", "attributes": who,
        "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group}]}}}})
    print("tester: the account holder, added now")

builds = call("builds", **{"filter[app]": app, "sort": "-uploadedDate", "limit": "5", "include": "buildBetaDetail"})
# IN_BETA_TESTING: the tester can install it. Processed alone does not mean that.
testing = {detail["id"]: detail["attributes"]["internalBuildState"] for detail in builds.get("included", [])}
for build in builds["data"]:
    about = build["attributes"]
    print("build", about["version"], about["processingState"], testing.get(build["id"]), about["uploadedDate"],
          "expired" if about["expired"] else "valid")

uploads = call(f"apps/{app}/buildUploads", limit="50")["data"]
for upload in sorted(uploads, key=lambda one: one["attributes"].get("createdDate") or "", reverse=True)[:3]:
    about = upload["attributes"]
    result = about.get("state") or {}
    print("upload", about.get("cfBundleVersion"), result.get("state"), about.get("createdDate"))
    for kind in ("errors", "warnings"):
        for note in result.get(kind) or []:
            print("  ", kind[:-1], note.get("code"), " ".join((note.get("description") or "").split())[:900])
