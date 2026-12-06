"""Email sign-in code tests (fake store, mailer and identity - no network)."""

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

from app import main
from app.auth import CurrentUser, TokenVerifier, get_verifier, rate_limiter
from app.config import Settings, get_settings
from app.account_deletion import DeletionService
from app.email_otp import OtpService


class MemStore:
    def __init__(self):
        self.d = {}

    def get(self, k):
        v = self.d.get(k)
        return dict(v) if v else None

    def put(self, k, v):
        self.d[k] = dict(v)

    def delete(self, k):
        self.d.pop(k, None)


class FakeMailer:
    def __init__(self):
        self.sent = []
        self.mails = []

    def send_code(self, to, code, ttl):
        self.sent.append((to, code))

    def send(self, to, subject, text, html):
        self.mails.append((to, subject))


class FakeIdentity:
    def __init__(self):
        self.users = {}
        self.deleted = []
        self.purged = []
        self.pending = set()
        self.revoked = []

    def uid_for_email(self, email):
        return self.users.setdefault(email, f"uid{len(self.users) + 1}")

    def custom_token(self, uid, device_id=None):
        return f"token-for-{uid}"

    def set_pending_deletion(self, uid, pending):
        (self.pending.add if pending else self.pending.discard)(uid)

    def revoke_sessions(self, uid):
        self.revoked.append(uid)

    def purge_data(self, uid):
        self.purged.append(uid)

    def delete_user(self, uid):
        self.deleted.append(uid)


class Clock:
    def __init__(self):
        self.t = 1_000_000.0

    def __call__(self):
        return self.t


def make(settings=None, domain_ok=True):
    clock = Clock()
    svc = OtpService(
        settings=settings or Settings(),
        store=MemStore(),
        mailer=FakeMailer(),
        identity=FakeIdentity(),
        pepper=b"p" * 32,
        clock=clock,
        domain_check=lambda _d: domain_ok,
    )
    return svc, clock


def code_for(svc):
    return svc.mailer.sent[-1][1]


def test_happy_path_and_normalization():
    svc, _ = make()
    svc.start("  Alice@Example.COM ")
    assert svc.mailer.sent[-1][0] == "alice@example.com"
    uid = svc.verify("alice@example.com", code_for(svc))
    assert uid == "uid1"
    # Same account next time.
    svc.store.d.clear()
    svc.start("alice@example.com")
    assert svc.verify("ALICE@example.com", code_for(svc)) == "uid1"


def test_code_is_single_use_and_stored_hashed():
    svc, clock = make()
    svc.start("a@b.co")
    code = code_for(svc)
    assert code not in str(svc.store.d)  # only an HMAC is stored
    svc.verify("a@b.co", code)
    with pytest.raises(HTTPException) as e:
        svc.verify("a@b.co", code)
    assert e.value.status_code == 400


def test_wrong_code_lockout():
    svc, _ = make()
    svc.start("a@b.co")
    good = code_for(svc)
    bad = "000000" if good != "000000" else "111111"
    for _ in range(5):
        with pytest.raises(HTTPException):
            svc.verify("a@b.co", bad)
    with pytest.raises(HTTPException):
        svc.verify("a@b.co", good)  # burned after max attempts


def test_expiry():
    svc, clock = make()
    svc.start("a@b.co")
    clock.t += 601
    with pytest.raises(HTTPException) as e:
        svc.verify("a@b.co", code_for(svc))
    assert e.value.status_code == 400


def test_resend_cooldown_and_hourly_cap():
    svc, clock = make()
    svc.start("a@b.co")
    with pytest.raises(HTTPException) as e:
        svc.start("a@b.co")
    assert e.value.status_code == 429
    for _ in range(4):
        clock.t += 61
        svc.start("a@b.co")
    clock.t += 61
    with pytest.raises(HTTPException) as e:
        svc.start("a@b.co")  # 6th within the hour
    assert e.value.status_code == 429
    clock.t += 3600
    svc.start("a@b.co")


def test_same_response_for_new_and_existing_accounts():
    svc, clock = make()
    svc.identity.users["old@b.co"] = "uidX"
    assert svc.start("old@b.co") == svc.start("new@b.co")


def test_invalid_email_rejected():
    svc, _ = make()
    for bad in ["", "no-at", "a@b", "a b@c.com"]:
        with pytest.raises(HTTPException):
            svc.start(bad)


# ----------------------------------------------------------- HTTP endpoints


class FakeVerifier(TokenVerifier):
    def __init__(self):
        pass

    def verify_id_token(self, token):
        if token == "alice":
            return CurrentUser("uid1", True, "alice@example.com")
        raise HTTPException(401, "bad")


class MemDeletions(MemStore):
    def all(self):
        return list(self.d.items())


DEVICE = "0f0f0f0f-1111-4222-8333-444444444444"


@pytest.fixture
def client():
    svc, clock = make()
    store_calls = []
    deletion = DeletionService(
        settings=Settings(),
        store=MemDeletions(),
        identity=svc.identity,
        mailer=svc.mailer,
        purge_objects=lambda uid: store_calls.append(f"users/{uid}/") or 3,
        clock=clock,
    )
    main.app.dependency_overrides[get_settings] = lambda: Settings()
    main.app.dependency_overrides[main.get_otp] = lambda: svc
    main.app.dependency_overrides[main.get_deletion] = lambda: deletion
    main.app.dependency_overrides[get_verifier] = lambda: FakeVerifier()
    rate_limiter._hits.clear()
    yield TestClient(main.app), svc, store_calls, deletion, clock
    main.app.dependency_overrides.clear()


def test_endpoints_issue_custom_token(client):
    c, svc, *_ = client
    r = c.post("/v1/auth/email/start", json={"email": "alice@example.com"})
    assert r.status_code == 200 and r.json()["sent"] is True
    r = c.post("/v1/auth/email/verify", json={"email": "alice@example.com", "code": code_for(svc), "deviceId": DEVICE})
    assert r.json() == {"customToken": "token-for-uid1", "pendingDeletion": None}
    r = c.post("/v1/auth/email/verify", json={"email": "alice@example.com", "code": "123456", "deviceId": DEVICE})
    assert r.status_code == 400


def test_delete_schedules_with_grace_then_purges(client):
    c, svc, store_calls, deletion, clock = client
    h = {"Authorization": "Bearer alice"}
    assert c.post("/v1/account/delete", json={"code": "123456"}).status_code == 401
    svc.identity.users["alice@example.com"] = "uid1"
    assert c.post("/v1/account/delete", headers=h, json={"code": "123456"}).status_code == 400
    svc.start("alice@example.com")
    r = c.post("/v1/account/delete", headers=h, json={"code": code_for(svc)})
    assert r.status_code == 200 and r.json()["scheduled"] is True
    # Nothing erased yet; data locked, sessions revoked, email #1 sent.
    assert store_calls == [] and svc.identity.deleted == [] and svc.identity.purged == []
    assert "uid1" in svc.identity.pending and svc.identity.revoked == ["uid1"]
    assert len(svc.mailer.mails) == 1 and "restore" in svc.mailer.mails[0][1].lower()

    # Signing in again reports the pending deletion.
    clock.t += 120
    svc.start("alice@example.com")
    r = c.post("/v1/auth/email/verify", json={"email": "alice@example.com", "code": code_for(svc), "deviceId": DEVICE})
    assert r.json()["pendingDeletion"] is not None

    # Day 15: exactly one reminder.
    clock.t += 15 * 86400
    assert deletion.run_due() == {"reminded": 1, "purged": 0}
    assert deletion.run_due() == {"reminded": 0, "purged": 0}
    assert len(svc.mailer.mails) == 2

    # Day 30: permanent purge.
    clock.t += 15 * 86400
    assert deletion.run_due() == {"reminded": 0, "purged": 1}
    assert store_calls == ["users/uid1/"] and svc.identity.purged == ["uid1"] and svc.identity.deleted == ["uid1"]
    assert deletion.status("uid1") is None


def test_restore_keeps_everything(client):
    c, svc, store_calls, deletion, clock = client
    deletion.schedule("uid1", "alice@example.com")
    r = c.post("/v1/account/restore", headers={"Authorization": "Bearer alice"})
    assert r.status_code == 200
    assert "uid1" not in svc.identity.pending and deletion.status("uid1") is None
    clock.t += 31 * 86400
    assert deletion.run_due() == {"reminded": 0, "purged": 0}
    assert store_calls == [] and svc.identity.purged == []


def test_start_fresh_purges_old_data_but_keeps_account(client):
    c, svc, store_calls, deletion, _ = client
    deletion.schedule("uid1", "alice@example.com")
    r = c.post("/v1/account/start-fresh", headers={"Authorization": "Bearer alice"})
    assert r.status_code == 200
    assert store_calls == ["users/uid1/"] and svc.identity.purged == ["uid1"]
    assert svc.identity.deleted == []  # same email keeps working
    assert "uid1" not in svc.identity.pending and deletion.status("uid1") is None
    # Restore/start-fresh only apply to scheduled accounts.
    assert c.post("/v1/account/restore", headers={"Authorization": "Bearer alice"}).status_code == 404


def test_verify_requires_a_device_id(client):
    c, svc = client[0], client[1]
    c.post("/v1/auth/email/start", json={"email": "alice@example.com"})
    r = c.post("/v1/auth/email/verify", json={"email": "alice@example.com", "code": code_for(svc)})
    assert r.status_code == 422


def test_email_endpoints_require_app_check_when_enabled(client):
    c = client[0]
    main.app.dependency_overrides[get_settings] = lambda: Settings(require_app_check=True)
    assert c.post("/v1/auth/email/start", json={"email": "alice@example.com"}).status_code == 401
    r = c.post("/v1/auth/email/verify", json={"email": "alice@example.com", "code": "123456", "deviceId": DEVICE})
    assert r.status_code == 401


def test_undeliverable_domain_is_rejected_before_sending():
    svc, _ = make()
    svc.domain_check = lambda d: d != "gmial.con"
    with pytest.raises(HTTPException) as e:
        svc.start("someone@gmial.con")
    assert e.value.status_code == 422
    assert "typo" in e.value.detail
    assert svc.mailer.sent == [] if hasattr(svc.mailer, "sent") else True
    svc.start("someone@gmail.com")  # real domains still work


def test_refused_recipient_is_reported_as_a_typo():
    import smtplib

    svc, _ = make()

    def refuse(*_a, **_k):
        raise smtplib.SMTPRecipientsRefused({"x@example.com": (550, b"no such user")})

    svc.mailer.send_code = refuse
    with pytest.raises(HTTPException) as e:
        svc.start("x@example.com")
    assert e.value.status_code == 422


def test_token_signing_failure_is_a_clear_503():
    from app.email_otp import FirebaseIdentity

    import firebase_admin.auth as fa

    orig = fa.create_custom_token
    fa.create_custom_token = lambda *a, **k: (_ for _ in ()).throw(RuntimeError("signBlob denied"))
    try:
        with pytest.raises(HTTPException) as e:
            FirebaseIdentity.__new__(FirebaseIdentity).custom_token("uid1", "0f0f0f0f-1111-4222-8333-444444444444")
        assert e.value.status_code == 503
    finally:
        fa.create_custom_token = orig
