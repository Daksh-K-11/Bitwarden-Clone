"""Account deletion with a 30-day grace period.

Timeline (defaults):
  day 0   user deletes (typed confirmation + fresh email code in the app)
          -> account flagged `pendingDeletion` (custom claim: the security
             rules lock all data), every device signed out, email #1 sent
  day 15  reminder email #2 ("15 days left to restore")
  day 30  permanent purge: R2 objects, Firestore data, auth user

Signing in again with the same email during the grace period offers
"Restore" (clear the flag, data intact) or "Start fresh" (permanent purge now,
same email/uid continues with an empty account).

State lives in the server-only Firestore collection `_deletions/{uid}`.
`run_due()` is idempotent; the broker runs it periodically and it can also be
run from cron: `python -m app.jobs`.
"""

from __future__ import annotations

import html
import logging
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Callable, Protocol

from fastapi import HTTPException, status

from .config import Settings
from .email_otp import Identity, Mailer

log = logging.getLogger("citadel.deletion")

DAY = 86400


class DeletionStore(Protocol):
    def get(self, uid: str) -> dict | None: ...
    def put(self, uid: str, value: dict) -> None: ...
    def delete(self, uid: str) -> None: ...
    def all(self) -> list[tuple[str, dict]]: ...


class FirestoreDeletionStore:
    def __init__(self) -> None:
        from firebase_admin import firestore

        self._col = firestore.client().collection("_deletions")

    def get(self, uid: str) -> dict | None:
        snap = self._col.document(uid).get()
        return snap.to_dict() if snap.exists else None

    def put(self, uid: str, value: dict) -> None:
        self._col.document(uid).set(value)

    def delete(self, uid: str) -> None:
        self._col.document(uid).delete()

    def all(self) -> list[tuple[str, dict]]:
        return [(d.id, d.to_dict()) for d in self._col.stream()]


def _date(ts: float) -> str:
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%d %B %Y")


def _iso(ts: float) -> str:
    return datetime.fromtimestamp(ts, tz=timezone.utc).isoformat()


@dataclass
class DeletionService:
    settings: Settings
    store: DeletionStore
    identity: Identity
    mailer: Mailer
    purge_objects: Callable[[str], int] | None = None
    clock: Callable[[], float] = time.time

    @property
    def grace(self) -> int:
        return self.settings.deletion_grace_days * DAY

    # ---------------------------------------------------------------- user

    def schedule(self, uid: str, email: str) -> float:
        now = self.clock()
        existing = self.store.get(uid)
        if existing:
            return existing["purgeAt"]
        purge_at = now + self.grace
        self.store.put(uid, {"email": email, "requestedAt": now, "purgeAt": purge_at, "remindersSent": 0})
        self.identity.set_pending_deletion(uid, True)
        self.identity.revoke_sessions(uid)
        self._mail(uid, email, purge_at, first=True)
        log.info("deletion scheduled uid=%s purgeAt=%s", uid, _iso(purge_at))
        return purge_at

    def status(self, uid: str) -> dict | None:
        rec = self.store.get(uid)
        if not rec:
            return None
        return {"purgeAt": _iso(rec["purgeAt"]), "requestedAt": _iso(rec["requestedAt"])}

    def restore(self, uid: str) -> None:
        if not self.store.get(uid):
            raise HTTPException(status.HTTP_404_NOT_FOUND, "This account is not scheduled for deletion")
        self.identity.set_pending_deletion(uid, False)
        self.store.delete(uid)
        log.info("deletion cancelled (restored) uid=%s", uid)

    def start_fresh(self, uid: str) -> None:
        """Permanently erases the old data now; the email/uid stays usable."""
        if not self.store.get(uid):
            raise HTTPException(status.HTTP_404_NOT_FOUND, "This account is not scheduled for deletion")
        self._purge(uid, delete_user=False)
        self.identity.set_pending_deletion(uid, False)
        self.store.delete(uid)
        log.info("old data purged, starting fresh uid=%s", uid)

    # ----------------------------------------------------------------- jobs

    def run_due(self) -> dict:
        now = self.clock()
        reminded = purged = 0
        reminder_at = self.settings.deletion_reminder_after_days * DAY
        for uid, rec in self.store.all():
            try:
                if now >= rec["purgeAt"]:
                    self._purge(uid, delete_user=True)
                    self.store.delete(uid)
                    purged += 1
                    log.info("account permanently deleted uid=%s", uid)
                elif rec.get("remindersSent", 0) < 2 and now >= rec["requestedAt"] + reminder_at:
                    # Mark first so a crash after sending cannot spam.
                    rec["remindersSent"] = 2
                    self.store.put(uid, rec)
                    self._mail(uid, rec["email"], rec["purgeAt"], first=False)
                    reminded += 1
            except Exception as exc:  # noqa: BLE001 - keep processing others
                log.error("deletion job failed uid=%s: %s", uid, type(exc).__name__)
        return {"reminded": reminded, "purged": purged}

    # -------------------------------------------------------------- helpers

    def _purge(self, uid: str, *, delete_user: bool) -> None:
        if self.purge_objects is not None:
            self.purge_objects(uid)
        self.identity.purge_data(uid)
        if delete_user:
            self.identity.delete_user(uid)

    def _mail(self, uid: str, email: str, purge_at: float, *, first: bool) -> None:
        days_left = max(0, round((purge_at - self.clock()) / DAY))
        when = _date(purge_at)
        subject = (
            "Your Citadel account has been deleted - you can restore it until " + when
            if first
            else f"Reminder: {days_left} days left to restore your Citadel account"
        )
        text = (
            ("Your Citadel account and its encrypted vault were deleted.\n\n" if first else "This is a reminder.\n\n")
            + f"Your data is kept for {days_left} more days and will be permanently erased on {when}.\n"
            "To restore it, open Citadel, continue with this email address, and choose \"Restore my vault\".\n"
            "After that date the data cannot be recovered by anyone.\n\n"
            "If you deleted your account on purpose, no action is needed.\n"
        )
        e = html.escape
        body = f"""<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;max-width:460px;margin:auto;padding:28px;background:#0E1016;color:#F3F4F8;border-radius:20px">
<div style="font-size:15px;color:#9BA1B0">Citadel account</div>
<div style="font-size:22px;font-weight:800;margin:14px 0">{e('Your account was deleted' if first else f'{days_left} days left to restore')}</div>
<div style="font-size:14px;line-height:1.55">Your encrypted vault is kept until <b>{e(when)}</b>, then permanently erased.<br><br>
To restore it, open Citadel, continue with this email, and choose <b>Restore my vault</b>. After that date nothing can be recovered.</div>
<div style="font-size:12px;color:#5F6577;margin-top:22px">Deleted it on purpose? No action needed.</div>
</div>"""
        try:
            self.mailer.send(email, subject, text, body)
            if first:
                rec = self.store.get(uid)
                if rec is not None:
                    rec["remindersSent"] = 1
                    self.store.put(uid, rec)
        except Exception as exc:  # noqa: BLE001
            log.error("deletion email failed uid=%s: %s", uid, type(exc).__name__)
