"""Citadel storage broker.

Issues short-lived, single-object presigned URLs for Cloudflare R2 so the
mobile app never holds storage credentials. Everything uploaded through these
URLs is already end-to-end encrypted on the device; this service never sees
plaintext, vault keys or master passwords, and never proxies object bytes.

Object keys are always derived server-side: users/{firebase uid}/{kind}/{uuid}
"""

from __future__ import annotations

import asyncio
import logging
import re
import time
from contextlib import asynccontextmanager
from enum import Enum
from functools import lru_cache

from fastapi import Depends, FastAPI, HTTPException, Request, status
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel, Field

from .account_deletion import DeletionService, FirestoreDeletionStore
from .auth import CurrentUser, active_user, current_user, ensure_firebase, rate_limiter, require_app_check
from .config import Settings, get_settings
from .email_otp import (
    ConsoleMailer,
    FirebaseIdentity,
    FirestoreOtpStore,
    OtpService,
    SmtpMailer,
    make_pepper,
    normalize_email,
)
from .storage import ObjectStore, R2Store
from .devices import SIGNED_OUT, DeviceDirectory, FirestoreDeviceDirectory, is_active, verify_bind
from .tombstones import FirestoreTombstoneStore, TombstoneCollector

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
log = logging.getLogger("citadel.api")

@asynccontextmanager
async def lifespan(_app: FastAPI):
    settings = get_settings()
    task = asyncio.create_task(_jobs_loop(settings)) if settings.jobs_enabled else None
    yield
    if task:
        task.cancel()


async def _jobs_loop(settings: Settings) -> None:
    """Deletion reminders/purges (every interval) and tombstone GC (daily)."""
    last_sweep = 0.0
    while True:
        try:
            result = await run_in_threadpool(_deletion_service(id(settings)).run_due)
            if any(result.values()):
                log.info("deletion jobs: %s", result)
        except Exception as exc:  # noqa: BLE001
            log.error("deletion jobs failed: %s", type(exc).__name__)
        if time.time() - last_sweep >= settings.tombstone_sweep_interval_hours * 3600:
            try:
                result = await run_in_threadpool(_tombstone_collector(settings).run)
                log.info("tombstone sweep: %s", result)
                last_sweep = time.time()
            except Exception as exc:  # noqa: BLE001
                log.error("tombstone sweep failed: %s", type(exc).__name__)
        await asyncio.sleep(settings.jobs_interval_seconds)


def _tombstone_collector(settings: Settings) -> TombstoneCollector:
    ensure_firebase(settings)
    return TombstoneCollector(FirestoreTombstoneStore(), settings.tombstone_ttl_days)


app = FastAPI(
    title="Citadel storage broker",
    version="1.1.0",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
    lifespan=lifespan,
)

_UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
_SHA256 = re.compile(r"^[0-9a-f]{64}$")


class ObjectKind(str, Enum):
    attachment = "attachment"
    backup = "backup"


@lru_cache
def _r2(settings_id: int) -> R2Store:  # cache per settings instance
    return R2Store(get_settings())


def get_store(settings: Settings = Depends(get_settings)) -> ObjectStore:
    if not settings.r2_configured:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "File storage is unavailable")
    return _r2(id(settings))


def get_optional_store(settings: Settings = Depends(get_settings)) -> ObjectStore | None:
    return _r2(id(settings)) if settings.r2_configured else None


def object_key(uid: str, kind: ObjectKind, object_id: str) -> str:
    if not _UUID.match(object_id):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "objectId must be a lowercase UUID")
    if not re.fullmatch(r"[A-Za-z0-9]{1,128}", uid):
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Unexpected user id")
    return f"users/{uid}/{kind.value}/{object_id}"


class UploadRequest(BaseModel):
    kind: ObjectKind
    objectId: str
    size: int = Field(gt=0)
    sha256: str


class ObjectRequest(BaseModel):
    kind: ObjectKind
    objectId: str


class EmailStartRequest(BaseModel):
    email: str = Field(max_length=254)


class EmailVerifyRequest(BaseModel):
    email: str = Field(max_length=254)
    code: str = Field(max_length=12)
    # The signing-in device; the session is bound to it.
    deviceId: str = Field(pattern=r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


class BindRequest(BaseModel):
    deviceId: str = Field(pattern=r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
    ts: int
    sig: str = Field(max_length=200)


class DeleteAccountRequest(BaseModel):
    code: str = Field(max_length=12)


@lru_cache
def _otp_service(settings_id: int) -> OtpService:
    settings = get_settings()
    ensure_firebase(settings)
    if settings.smtp_configured:
        mailer = SmtpMailer(settings)
    elif settings.env == "dev":
        mailer = ConsoleMailer()
    else:
        raise RuntimeError("SMTP is not configured")
    return OtpService(
        settings=settings,
        store=FirestoreOtpStore(),
        mailer=mailer,
        identity=FirebaseIdentity(),
        pepper=make_pepper(settings),
    )


def get_otp(settings: Settings = Depends(get_settings)) -> OtpService:
    return _otp_service(id(settings))


@lru_cache
def _deletion_service(settings_id: int) -> DeletionService:
    settings = get_settings()
    otp = _otp_service(settings_id)
    store = _r2(settings_id) if settings.r2_configured else None
    return DeletionService(
        settings=settings,
        store=FirestoreDeletionStore(),
        identity=otp.identity,
        mailer=otp.mailer,
        purge_objects=(lambda uid: store.delete_prefix(f"users/{uid}/")) if store else None,
    )


def get_deletion(settings: Settings = Depends(get_settings)) -> DeletionService:
    return _deletion_service(id(settings))


def _client_ip(request: Request) -> str:
    if get_settings().trust_forwarded_for:
        fwd = request.headers.get("x-forwarded-for", "")
        if fwd:
            return fwd.split(",")[0].strip()[:64]
    return request.client.host if request.client else "unknown"


@app.middleware("http")
async def security_headers(request: Request, call_next):
    response = await call_next(request)
    # Responses can carry sign-in tokens and grants: never cache, never sniff.
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response


@app.get("/")
def health():
    return "Hi"


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


def get_devices(settings: Settings = Depends(get_settings)) -> DeviceDirectory:
    ensure_firebase(settings)
    return FirestoreDeviceDirectory()


def bound_user(user: CurrentUser = Depends(active_user), devices: DeviceDirectory = Depends(get_devices)) -> CurrentUser:
    """Active account *and* a session bound to a registered, non-revoked device."""
    if not is_active(devices, user.uid, user.device_id):
        raise HTTPException(status.HTTP_403_FORBIDDEN, SIGNED_OUT)
    return user


@app.post("/v1/storage/upload-url")
def upload_url(
    req: UploadRequest,
    user: CurrentUser = Depends(bound_user),
    settings: Settings = Depends(get_settings),
    store: ObjectStore = Depends(get_store),
):
    limit = settings.max_attachment_bytes if req.kind is ObjectKind.attachment else settings.max_backup_bytes
    if req.size > limit:
        raise HTTPException(status.HTTP_413_CONTENT_TOO_LARGE, "Object too large")
    if not _SHA256.match(req.sha256):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "sha256 must be 64 lowercase hex chars")
    key = object_key(user.uid, req.kind, req.objectId)
    url, headers = store.presign_put(key, req.size, settings.url_ttl_seconds)
    log.info("upload grant uid=%s kind=%s size=%d", user.uid, req.kind.value, req.size)
    return {"url": url, "headers": headers, "expiresIn": settings.url_ttl_seconds}


@app.post("/v1/storage/download-url")
def download_url(
    req: ObjectRequest,
    user: CurrentUser = Depends(bound_user),
    settings: Settings = Depends(get_settings),
    store: ObjectStore = Depends(get_store),
):
    key = object_key(user.uid, req.kind, req.objectId)
    if not store.exists(key):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Object not found")
    return {"url": store.presign_get(key, settings.url_ttl_seconds), "expiresIn": settings.url_ttl_seconds}


@app.post("/v1/storage/delete")
def delete_object(
    req: ObjectRequest,
    user: CurrentUser = Depends(bound_user),
    store: ObjectStore = Depends(get_store),
):
    store.delete(object_key(user.uid, req.kind, req.objectId))
    log.info("delete uid=%s kind=%s", user.uid, req.kind.value)
    return {"deleted": True}



# --------------------------------------------------------------- email sign-in


@app.post("/v1/auth/email/start")
async def email_start(
    req: EmailStartRequest,
    request: Request,
    otp: OtpService = Depends(get_otp),
    _: None = Depends(require_app_check),
):
    """Emails a 6-digit sign-in code. Same response for new and existing accounts."""
    rate_limiter.check(f"ip-start:{_client_ip(request)}", 10)
    return await run_in_threadpool(otp.start, req.email)


@app.post("/v1/auth/email/verify")
async def email_verify(
    req: EmailVerifyRequest,
    request: Request,
    _: None = Depends(require_app_check),
    otp: OtpService = Depends(get_otp),
    deletion: DeletionService = Depends(get_deletion),
):
    """Exchanges a valid code for a Firebase custom token (creates the account if new)."""
    rate_limiter.check(f"ip-verify:{_client_ip(request)}", 30)
    uid = await run_in_threadpool(otp.verify, req.email, req.code)
    token = await run_in_threadpool(otp.identity.custom_token, uid, req.deviceId)
    pending = await run_in_threadpool(deletion.status, uid)
    log.info("email sign-in uid=%s pendingDeletion=%s", uid, bool(pending))
    # If the account is scheduled for deletion the app asks: restore or start fresh.
    return {"customToken": token, "pendingDeletion": pending}


@app.post("/v1/auth/bind")
async def bind_session(
    req: BindRequest,
    user: CurrentUser = Depends(active_user),
    otp: OtpService = Depends(get_otp),
    devices: DeviceDirectory = Depends(get_devices),
):
    """Binds the caller's session to one of its registered devices. Proof is a
    fresh signature by that device's key. Returns a new sign-in token that
    carries the device id; a revoked device can never obtain one."""
    rate_limiter.check(f"bind:{user.uid}", 10)
    await run_in_threadpool(verify_bind, devices, user.uid, req.deviceId, req.ts, req.sig, time.time())
    token = await run_in_threadpool(otp.identity.custom_token, user.uid, req.deviceId)
    log.info("session bound uid=%s", user.uid)
    return {"customToken": token}


@app.post("/v1/account/delete")
async def delete_account(
    req: DeleteAccountRequest,
    user: CurrentUser = Depends(current_user),
    otp: OtpService = Depends(get_otp),
    deletion: DeletionService = Depends(get_deletion),
):
    """Schedules the account for deletion (30-day grace). Requires a valid
    session *and* a fresh email code. Data is locked immediately and every
    device is signed out; it is erased permanently when the grace period ends."""
    if not user.email:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Account has no email")
    uid = await run_in_threadpool(otp.verify, normalize_email(user.email), req.code)
    if uid != user.uid:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Code does not belong to this account")
    await run_in_threadpool(deletion.schedule, user.uid, normalize_email(user.email))
    return {"scheduled": True, **(await run_in_threadpool(deletion.status, user.uid))}


@app.post("/v1/account/restore")
async def restore_account(user: CurrentUser = Depends(current_user), deletion: DeletionService = Depends(get_deletion)):
    """Cancels a scheduled deletion; all data comes back untouched."""
    await run_in_threadpool(deletion.restore, user.uid)
    return {"restored": True}


@app.post("/v1/account/start-fresh")
async def start_fresh(user: CurrentUser = Depends(current_user), deletion: DeletionService = Depends(get_deletion)):
    """Permanently erases the previous (scheduled-for-deletion) data now and
    continues with an empty account on the same email."""
    await run_in_threadpool(deletion.start_fresh, user.uid)
    return {"purged": True}
