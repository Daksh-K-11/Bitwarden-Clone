"""Device-bound sessions.

Every sign-in token the server mints carries the device id (`did` claim).
The database rules refuse a session whose device is revoked, and storage
grants require an active device. A session can be re-bound (e.g. tokens
issued before binding existed) only with proof of possession: a fresh
Ed25519 signature by the device's registered key, which never leaves that
device's secure storage.
"""

from __future__ import annotations

import base64
import binascii
from typing import Protocol

from fastapi import HTTPException, status

BIND_WINDOW_SECONDS = 300
SIGNED_OUT = "This device is signed out. Sign in again with your email to continue."


def bind_statement(uid: str, device_id: str, ts: int) -> bytes:
    return f"citadel-session-bind:v1|{uid}|{device_id}|{ts}".encode()


class DeviceDirectory(Protocol):
    def get(self, uid: str, device_id: str) -> dict | None: ...


class FirestoreDeviceDirectory:
    def __init__(self) -> None:
        from firebase_admin import firestore

        self._db = firestore.client()

    def get(self, uid: str, device_id: str) -> dict | None:
        snap = self._db.collection("users").document(uid).collection("devices").document(device_id).get()
        return snap.to_dict() if snap.exists else None


def is_active(directory: DeviceDirectory, uid: str, device_id: str | None) -> bool:
    if not device_id:
        return False
    doc = directory.get(uid, device_id)
    return doc is not None and doc.get("revoked") is not True


def verify_bind(directory: DeviceDirectory, uid: str, device_id: str, ts: int, sig_b64: str, now: float) -> None:
    """Raises 403 unless `sig_b64` is a fresh signature by the active device's key."""
    from cryptography.exceptions import InvalidSignature
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey

    # 403 = revoked or bad proof (the app wipes, as for a revocation);
    # 409 = not registered and 400 = clock off (the app asks to sign in
    # again / fix the clock and never wipes for these).
    denied = HTTPException(status.HTTP_403_FORBIDDEN, SIGNED_OUT)
    if abs(now - ts) > BIND_WINDOW_SECONDS:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Check this device's date and time, then try again.")
    doc = directory.get(uid, device_id)
    if doc is None:
        raise HTTPException(status.HTTP_409_CONFLICT, SIGNED_OUT)
    if doc.get("revoked") is True:
        raise denied
    try:
        public_key = base64.b64decode(doc.get("signPublicKey", ""), validate=True)
        signature = base64.b64decode(sig_b64, validate=True)
        if len(public_key) != 32 or len(signature) != 64:
            raise denied
        Ed25519PublicKey.from_public_bytes(public_key).verify(signature, bind_statement(uid, device_id, ts))
    except (InvalidSignature, ValueError, binascii.Error):
        raise denied from None
