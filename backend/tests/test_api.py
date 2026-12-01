"""Broker API tests with fake auth and a fake object store (no network)."""

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

from app import main
from app.auth import CurrentUser, TokenVerifier, get_verifier, rate_limiter
from app.config import Settings, get_settings

OID = "123e4567-e89b-42d3-a456-426614174000"
DEVICE = "0f0f0f0f-1111-4222-8333-444444444444"
SHA = "a" * 64


class FakeVerifier(TokenVerifier):
    def __init__(self):
        pass

    def verify_id_token(self, token):
        if token == "alice":
            return CurrentUser("aliceUid", True, device_id=DEVICE)
        if token == "alice-revoked-device":
            return CurrentUser("aliceUid", True, device_id="0f0f0f0f-9999-4222-8333-444444444444")
        if token == "alice-unbound":
            return CurrentUser("aliceUid", True)
        if token == "unverified":
            return CurrentUser("bobUid", False)
        raise HTTPException(401, "bad")

    def verify_app_check(self, token):
        if token != "ok":
            raise HTTPException(401, "bad app check")


class PendingVerifier(FakeVerifier):
    def verify_id_token(self, token):
        return CurrentUser("aliceUid", True, "alice@example.com", pending_deletion=True)


class FakeDevices:
    def __init__(self):
        self.docs = {
            ("aliceUid", DEVICE): {"revoked": False},
            ("aliceUid", "0f0f0f0f-9999-4222-8333-444444444444"): {"revoked": True},
        }

    def get(self, uid, device_id):
        return self.docs.get((uid, device_id))


class FakeStore:
    def __init__(self):
        self.objects = {f"users/aliceUid/attachment/{OID}", f"users/eveUid/attachment/{OID}"}
        self.deleted = []

    def presign_put(self, key, size, ttl):
        return f"https://r2.example/{key}?sig&len={size}", {"Content-Type": "application/octet-stream"}

    def presign_get(self, key, ttl):
        return f"https://r2.example/{key}?sig"

    def exists(self, key):
        return key in self.objects

    def delete(self, key):
        self.deleted.append(key)

    def delete_prefix(self, prefix):
        hit = [k for k in self.objects if k.startswith(prefix)]
        self.deleted.extend(hit)
        return len(hit)


@pytest.fixture
def ctx():
    store = FakeStore()
    settings = Settings(r2_account_id="x", r2_access_key_id="x", r2_secret_access_key="x", max_attachment_bytes=1000)
    main.app.dependency_overrides[get_settings] = lambda: settings
    main.app.dependency_overrides[get_verifier] = lambda: FakeVerifier()
    main.app.dependency_overrides[main.get_store] = lambda: store
    main.app.dependency_overrides[main.get_devices] = lambda: FakeDevices()
    rate_limiter._hits.clear()
    yield TestClient(main.app), store, settings
    main.app.dependency_overrides.clear()


H = {"Authorization": "Bearer alice"}


def test_root_health_unchanged(ctx):
    client, _, _ = ctx
    assert client.get("/").json() == "Hi"


def test_requires_auth(ctx):
    client, _, _ = ctx
    assert client.post("/v1/storage/upload-url", json={}).status_code in (401, 422)
    r = client.post("/v1/storage/upload-url", json={"kind": "attachment", "objectId": OID, "size": 10, "sha256": SHA})
    assert r.status_code == 401
    r = client.post("/v1/storage/upload-url", headers={"Authorization": "Bearer nope"},
                    json={"kind": "attachment", "objectId": OID, "size": 10, "sha256": SHA})
    assert r.status_code == 401


def test_unverified_email_rejected(ctx):
    client, _, _ = ctx
    r = client.post("/v1/storage/upload-url", headers={"Authorization": "Bearer unverified"},
                    json={"kind": "attachment", "objectId": OID, "size": 10, "sha256": SHA})
    assert r.status_code == 403


def test_upload_key_is_scoped_to_caller(ctx):
    client, _, _ = ctx
    r = client.post("/v1/storage/upload-url", headers=H, json={"kind": "attachment", "objectId": OID, "size": 10, "sha256": SHA})
    assert r.status_code == 200
    assert f"users/aliceUid/attachment/{OID}" in r.json()["url"]


@pytest.mark.parametrize("oid", ["../eveUid/attachment/x", "ABC", OID.upper(), f"{OID}/../../x"])
def test_path_traversal_rejected(ctx, oid):
    client, _, _ = ctx
    r = client.post("/v1/storage/download-url", headers=H, json={"kind": "attachment", "objectId": oid})
    assert r.status_code == 422


def test_size_limit_and_checksum_format(ctx):
    client, _, _ = ctx
    r = client.post("/v1/storage/upload-url", headers=H, json={"kind": "attachment", "objectId": OID, "size": 5000, "sha256": SHA})
    assert r.status_code == 413
    r = client.post("/v1/storage/upload-url", headers=H, json={"kind": "attachment", "objectId": OID, "size": 10, "sha256": "zz"})
    assert r.status_code == 422


def test_download_only_own_objects(ctx):
    client, _, _ = ctx
    r = client.post("/v1/storage/download-url", headers=H, json={"kind": "attachment", "objectId": OID})
    assert r.status_code == 200 and "users/aliceUid/" in r.json()["url"]
    r = client.post("/v1/storage/download-url", headers=H, json={"kind": "backup", "objectId": OID})
    assert r.status_code == 404


def test_immediate_purge_endpoint_removed(ctx):
    # Deletion always goes through the 30-day grace period now.
    client, _, _ = ctx
    assert client.post("/v1/account/purge-objects", headers=H, json={"confirm": True}).status_code in (404, 405)


def test_storage_refused_while_pending_deletion(ctx):
    client, _, _ = ctx
    main.app.dependency_overrides[get_verifier] = lambda: PendingVerifier()
    r = client.post("/v1/storage/download-url", headers=H, json={"kind": "attachment", "objectId": OID})
    assert r.status_code == 403

def test_app_check_enforced_when_enabled(ctx):
    client, _, settings = ctx
    settings.require_app_check = True
    body = {"kind": "attachment", "objectId": OID, "size": 10, "sha256": SHA}
    assert client.post("/v1/storage/upload-url", headers=H, json=body).status_code == 401
    assert client.post("/v1/storage/upload-url", headers={**H, "X-Firebase-AppCheck": "bad"}, json=body).status_code == 401
    assert client.post("/v1/storage/upload-url", headers={**H, "X-Firebase-AppCheck": "ok"}, json=body).status_code == 200


def test_rate_limit(ctx):
    client, _, settings = ctx
    settings.rate_limit_per_minute = 3
    body = {"kind": "attachment", "objectId": OID}
    codes = [client.post("/v1/storage/download-url", headers=H, json=body).status_code for _ in range(5)]
    assert codes[:3] == [200, 200, 200] and codes[3:] == [429, 429]


def test_security_headers_and_minimal_health(ctx):
    client, _, _ = ctx
    r = client.get("/healthz")
    assert r.json() == {"status": "ok"}  # no configuration details
    assert r.headers["cache-control"] == "no-store"
    assert r.headers["x-content-type-options"] == "nosniff"


def test_production_is_the_default_env():
    from app.config import Settings

    assert Settings.model_fields["env"].default == "production"


def test_storage_requires_an_active_bound_device(ctx):
    client, _, _ = ctx
    body = {"kind": "attachment", "objectId": OID}
    assert client.post("/v1/storage/download-url", headers=H, json=body).status_code == 200
    for token in ("alice-unbound", "alice-revoked-device"):
        r = client.post("/v1/storage/download-url", headers={"Authorization": f"Bearer {token}"}, json=body)
        assert r.status_code == 403
        assert "signed out" in r.json()["detail"]


# ------------------------------------------------------------ session binding

import base64  # noqa: E402
import time  # noqa: E402

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey  # noqa: E402
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat  # noqa: E402

from app.devices import bind_statement  # noqa: E402


class TokenIdentity:
    def custom_token(self, uid, device_id=None):
        return f"token:{uid}:{device_id}"


class FakeOtp:
    identity = TokenIdentity()


@pytest.fixture
def bind_ctx(ctx):
    client, _, _ = ctx
    key = Ed25519PrivateKey.generate()
    pub = base64.b64encode(key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)).decode()
    devices = FakeDevices()
    devices.docs[("aliceUid", DEVICE)] = {"revoked": False, "signPublicKey": pub}
    devices.docs[("aliceUid", "0f0f0f0f-9999-4222-8333-444444444444")] = {"revoked": True, "signPublicKey": pub}
    main.app.dependency_overrides[main.get_devices] = lambda: devices
    main.app.dependency_overrides[main.get_otp] = lambda: FakeOtp()

    def signed(device_id=DEVICE, ts=None, uid="aliceUid", signer=key):
        ts = int(time.time()) if ts is None else ts
        sig = base64.b64encode(signer.sign(bind_statement(uid, device_id, ts))).decode()
        return {"deviceId": device_id, "ts": ts, "sig": sig}

    return client, signed


def test_bind_issues_a_device_bound_token_for_a_valid_proof(bind_ctx):
    client, signed = bind_ctx
    r = client.post("/v1/auth/bind", headers={"Authorization": "Bearer alice-unbound"}, json=signed())
    assert r.status_code == 200
    assert r.json()["customToken"] == f"token:aliceUid:{DEVICE}"


def test_bind_rejects_revoked_unknown_stale_and_forged(bind_ctx):
    client, signed = bind_ctx
    h = {"Authorization": "Bearer alice-unbound"}
    revoked = "0f0f0f0f-9999-4222-8333-444444444444"
    unknown = "0f0f0f0f-7777-4222-8333-444444444444"
    cases = [
        (signed(device_id=revoked), 403),  # revoked device, valid key
        (signed(signer=Ed25519PrivateKey.generate()), 403),  # someone else's key
        (signed(uid="mallory"), 403),  # signature for another account
        (signed(device_id=unknown), 409),  # not registered
        (signed(ts=int(time.time()) - 3600), 400),  # replayed / clock off
    ]
    for body, expected in cases:
        assert client.post("/v1/auth/bind", headers=h, json=body).status_code == expected
    assert client.post("/v1/auth/bind", json=signed()).status_code == 401
