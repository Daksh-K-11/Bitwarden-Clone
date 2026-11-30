"""Deploys firebase/firestore.rules (+ the `payload` index exemption) using
backend/service-account.json via the Firebase Rules / Firestore Admin REST
APIs. Works with a plain Firebase Admin SDK service account (the Firebase CLI
additionally needs Service Usage permissions).

    venv\\Scripts\\python scripts\\deploy_firestore_rules.py
"""

import json
import pathlib
import sys
import time

import google.auth.transport.requests
from google.oauth2 import service_account

ROOT = pathlib.Path(__file__).resolve().parents[1]
SA = ROOT / "backend" / "service-account.json"
RULES = ROOT / "firebase" / "firestore.rules"

creds = service_account.Credentials.from_service_account_file(str(SA), scopes=["https://www.googleapis.com/auth/cloud-platform"])
s = google.auth.transport.requests.AuthorizedSession(creds)
project = json.loads(SA.read_text())["project_id"]
base = f"https://firebaserules.googleapis.com/v1/projects/{project}"


def check(r, what):
    if r.status_code >= 300:
        print(f"{what}: HTTP {r.status_code} {r.json().get('error', {}).get('message', '')}")
        sys.exit(1)
    return r.json()


# 1. Test-compile + create a ruleset.
source = {"files": [{"name": "firestore.rules", "content": RULES.read_text(encoding="utf-8")}]}
ruleset = check(s.post(f"{base}/rulesets", json={"source": source}), "create ruleset")
print("ruleset:", ruleset["name"].split("/")[-1])

# 2. Point the Firestore release at it (update if it exists, else create).
release_name = f"projects/{project}/releases/cloud.firestore"
body = {"name": release_name, "rulesetName": ruleset["name"]}
r = s.patch(f"https://firebaserules.googleapis.com/v1/{release_name}", json={"release": body})
if r.status_code == 404:
    r = s.post(f"{base}/releases", json=body)
check(r, "release")
print("released to cloud.firestore")

# 3. Exempt the ciphertext field from indexing (cheaper writes, no wasted index storage).
field = f"https://firestore.googleapis.com/v1/projects/{project}/databases/(default)/collectionGroups/records/fields/payload"
r = s.patch(f"{field}?updateMask=indexConfig", json={"indexConfig": {"indexes": []}})
if r.status_code < 300:
    print("index exemption for records.payload: requested")
else:
    print("index exemption skipped:", r.status_code, r.json().get("error", {}).get("message", "")[:120])
