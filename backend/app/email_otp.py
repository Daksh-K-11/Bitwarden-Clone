"""Passwordless sign-in with one-time email codes.

Flow: start(email) -> a 6-digit code is emailed -> verify(email, code) -> the
broker returns a Firebase *custom token* the app exchanges for a session.

The code only proves control of the email address (account identity). It is
unrelated to the vault: the master password never reaches this server and is
still required on every device to decrypt anything.

Storage: only HMAC-SHA256(pepper, email|code) is kept, with expiry, attempt
counter and send history, in the server-only Firestore collection `_otp`
(client security rules deny it by default).
"""

from __future__ import annotations

import hashlib
import hmac
import logging
import re
import secrets
import smtplib
import ssl
import time
from dataclasses import dataclass
from email.message import EmailMessage
from typing import Callable, Protocol

from fastapi import HTTPException, status

from .config import Settings

log = logging.getLogger("citadel.otp")

_EMAIL = re.compile(r"^[^@\s]{1,64}@[^@\s]{1,255}\.[^@\s]{2,63}$")


def normalize_email(raw: str) -> str:
    email = raw.strip().lower()
    if len(email) > 254 or not _EMAIL.match(email):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "Enter a valid email address")
    return email


def domain_accepts_mail(domain: str) -> bool:
    """False only when DNS says the domain cannot receive email (it does not
    exist, has no MX/A record, or publishes a "null MX"). Lookup failures and
    timeouts return True: never block a real user because DNS was slow."""
    try:
        import dns.exception
        import dns.resolver
    except ImportError:  # dependency missing: skip the check
        return True
    resolver = dns.resolver.Resolver()
    resolver.lifetime = 3.0
    try:
        answers = resolver.resolve(domain, "MX")
        hosts = [str(r.exchange).rstrip(".") for r in answers]
        return any(hosts)  # RFC 7505 null MX ("0 .") = no mail accepted
    except dns.resolver.NXDOMAIN:
        return False
    except dns.resolver.NoAnswer:
        # No MX: mail falls back to the domain's own address (RFC 5321).
        for rtype in ("A", "AAAA"):
            try:
                resolver.resolve(domain, rtype)
                return True
            except (dns.resolver.NoAnswer, dns.resolver.NXDOMAIN):
                continue
            except dns.exception.DNSException:
                return True
        return False
    except dns.exception.DNSException:
        return True


# --------------------------------------------------------------- interfaces


class OtpStore(Protocol):
    def get(self, key: str) -> dict | None: ...
    def put(self, key: str, value: dict) -> None: ...
    def delete(self, key: str) -> None: ...


class Mailer(Protocol):
    def send_code(self, to: str, code: str, ttl_minutes: int) -> None: ...
    def send(self, to: str, subject: str, text: str, html: str) -> None: ...


class Identity(Protocol):
    def uid_for_email(self, email: str) -> str: ...
    def custom_token(self, uid: str, device_id: str | None = None) -> str: ...
    def set_pending_deletion(self, uid: str, pending: bool) -> None: ...
    def revoke_sessions(self, uid: str) -> None: ...
    def purge_data(self, uid: str) -> None: ...
    def delete_user(self, uid: str) -> None: ...


# ------------------------------------------------------------ implementations


class FirestoreOtpStore:
    def __init__(self) -> None:
        from firebase_admin import firestore

        self._col = firestore.client().collection("_otp")

    def get(self, key: str) -> dict | None:
        snap = self._col.document(key).get()
        return snap.to_dict() if snap.exists else None

    def put(self, key: str, value: dict) -> None:
        self._col.document(key).set(value)

    def delete(self, key: str) -> None:
        self._col.document(key).delete()


class FirebaseIdentity:
    def uid_for_email(self, email: str) -> str:
        from firebase_admin import _auth_utils, auth

        try:
            try:
                user = auth.get_user_by_email(email)
                if not user.email_verified:
                    auth.update_user(user.uid, email_verified=True)
                return user.uid
            except auth.UserNotFoundError:
                return auth.create_user(email=email, email_verified=True).uid
        except _auth_utils.ConfigurationNotFoundError:
            log.error("Firebase Authentication not initialized for this project")
            raise HTTPException(
                status.HTTP_503_SERVICE_UNAVAILABLE,
                "Sign-in is temporarily unavailable. Please try again later.",
            ) from None

    def custom_token(self, uid: str, device_id: str | None = None) -> str:
        from firebase_admin import auth

        # `did` binds the session to one device (see app/devices.py).
        try:
            token = auth.create_custom_token(uid, {"did": device_id} if device_id else None)
        except Exception as exc:  # noqa: BLE001
            # Typical on Cloud Run without a key file: the runtime service
            # account needs "Service Account Token Creator" on itself and the
            # IAM Service Account Credentials API enabled (it signs via IAM).
            log.error("sign-in token signing failed: %s: %s", type(exc).__name__, str(exc)[:300])
            raise HTTPException(
                status.HTTP_503_SERVICE_UNAVAILABLE, "Sign-in is temporarily unavailable. Please try again later."
            ) from None
        return token.decode() if isinstance(token, bytes) else token

    def set_pending_deletion(self, uid: str, pending: bool) -> None:
        """Custom claim read by the security rules: while set, the account's
        data is locked (no reads/writes) - at no extra Firestore read cost."""
        from firebase_admin import auth

        claims = dict(auth.get_user(uid).custom_claims or {})
        if pending:
            claims["pendingDeletion"] = True
        else:
            claims.pop("pendingDeletion", None)
        auth.set_custom_user_claims(uid, claims or None)

    def revoke_sessions(self, uid: str) -> None:
        """Signs the account out on every device (refresh tokens revoked)."""
        from firebase_admin import auth

        auth.revoke_refresh_tokens(uid)

    def purge_data(self, uid: str) -> None:
        from firebase_admin import firestore

        db = firestore.client()
        db.recursive_delete(db.collection("users").document(uid))

    def delete_user(self, uid: str) -> None:
        from firebase_admin import auth

        try:
            auth.delete_user(uid)
        except auth.UserNotFoundError:
            pass


class SmtpMailer:
    def __init__(self, settings: Settings) -> None:
        self.s = settings

    def send_code(self, to: str, code: str, ttl_minutes: int) -> None:
        spaced = f"{code[:3]} {code[3:]}"
        self.send(
            to,
            f"{code} is your Citadel sign-in code",
            f"Your Citadel sign-in code is: {spaced}\n\n"
            f"It expires in {ttl_minutes} minutes. Never share this code with anyone.\n"
            "If you didn't try to sign in, you can ignore this email - your vault stays\n"
            "locked behind your master password.\n",
            f"""<div style="font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;max-width:440px;margin:auto;padding:28px;background:#0E1016;color:#F3F4F8;border-radius:20px">
<div style="font-size:15px;color:#9BA1B0">Citadel sign-in</div>
<div style="font-size:38px;letter-spacing:8px;font-weight:800;margin:18px 0;color:#8B6CFF">{spaced}</div>
<div style="font-size:14px;line-height:1.5">Enter this code in the app. It expires in {ttl_minutes} minutes.<br><b>Never share it with anyone.</b></div>
<div style="font-size:12px;color:#5F6577;margin-top:22px">Didn't request this? Ignore this email. Your vault can only be opened with your master password.</div>
</div>""",
        )

    def send(self, to: str, subject: str, text: str, html: str) -> None:
        msg = EmailMessage()
        msg["Subject"] = subject
        msg["From"] = f"{self.s.smtp_from_name} <{self.s.smtp_user}>"
        msg["To"] = to
        msg.set_content(text)
        msg.add_alternative(html, subtype="html")
        ctx = ssl.create_default_context()
        if self.s.smtp_port == 465:
            with smtplib.SMTP_SSL(self.s.smtp_host, self.s.smtp_port, context=ctx, timeout=20) as smtp:
                smtp.login(self.s.smtp_user, self.s.smtp_password)
                smtp.send_message(msg)
        else:
            with smtplib.SMTP(self.s.smtp_host, self.s.smtp_port, timeout=20) as smtp:
                smtp.starttls(context=ctx)
                smtp.login(self.s.smtp_user, self.s.smtp_password)
                smtp.send_message(msg)


class ConsoleMailer:
    """DEV ONLY: prints the code to the broker terminal instead of emailing."""

    def send_code(self, to: str, code: str, ttl_minutes: int) -> None:
        print(f"\n[DEV] Citadel sign-in code for {to}: {code}  (expires in {ttl_minutes} min)\n", flush=True)

    def send(self, to: str, subject: str, text: str, html: str) -> None:
        print(f"\n[DEV] email to {to}: {subject}\n{text}\n", flush=True)


# ------------------------------------------------------------------ service


@dataclass
class OtpService:
    settings: Settings
    store: OtpStore
    mailer: Mailer
    identity: Identity
    pepper: bytes
    clock: Callable[[], float] = time.time
    domain_check: Callable[[str], bool] = domain_accepts_mail

    @staticmethod
    def _key(email: str) -> str:
        return hashlib.sha256(email.encode()).hexdigest()

    def _hash(self, email: str, code: str) -> str:
        return hmac.new(self.pepper, f"{email}|{code}".encode(), hashlib.sha256).hexdigest()

    def start(self, raw_email: str) -> dict:
        email = normalize_email(raw_email)
        s, now = self.settings, self.clock()
        key = self._key(email)
        rec = self.store.get(key) or {}

        sent_at = rec.get("sentAt", 0)
        if now - sent_at < s.otp_resend_cooldown_seconds:
            wait = int(s.otp_resend_cooldown_seconds - (now - sent_at)) + 1
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, f"Please wait {wait}s before requesting another code")
        hour_start, hour_count = rec.get("hourStart", now), rec.get("hourCount", 0)
        if now - hour_start >= 3600:
            hour_start, hour_count = now, 0
        if hour_count >= s.otp_max_per_hour:
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many codes requested. Try again later.")
        # Catches typos like "gmial.con" before anything is sent. (A wrong
        # name at a real provider is only bounced later and cannot be seen
        # here.) Domain-level only, so it reveals nothing about accounts.
        if not self.domain_check(email.rsplit("@", 1)[1]):
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_CONTENT,
                "That email domain can't receive email. Check the address for typos.",
            )

        code = f"{secrets.randbelow(10**6):06d}"
        self.store.put(
            key,
            {
                "hash": self._hash(email, code),
                "expiresAt": now + s.otp_ttl_seconds,
                "attempts": 0,
                "sentAt": now,
                "hourStart": hour_start,
                "hourCount": hour_count + 1,
            },
        )
        try:
            self.mailer.send_code(email, code, s.otp_ttl_seconds // 60)
        except smtplib.SMTPRecipientsRefused:
            log.info("mail refused for recipient key=%s", key[:12])
            raise HTTPException(
                status.HTTP_422_UNPROCESSABLE_CONTENT,
                "That address can't receive email. Check it for typos.",
            ) from None
        except Exception as exc:  # noqa: BLE001
            log.error("mail delivery failed: %s", type(exc).__name__)
            raise HTTPException(status.HTTP_502_BAD_GATEWAY, "Could not send the email. Try again shortly.") from None
        log.info("code sent key=%s", key[:12])
        # Same response whether or not an account exists (no enumeration).
        return {"sent": True, "cooldown": s.otp_resend_cooldown_seconds, "expiresIn": s.otp_ttl_seconds}

    def verify(self, raw_email: str, code: str) -> str:
        """Returns the account uid on success (creating the account if new)."""
        email = normalize_email(raw_email)
        code = re.sub(r"\D", "", code or "")
        key = self._key(email)
        rec = self.store.get(key)
        invalid = HTTPException(status.HTTP_400_BAD_REQUEST, "That code is invalid or has expired")
        if not rec or "hash" not in rec or self.clock() > rec.get("expiresAt", 0):
            raise invalid
        if rec.get("attempts", 0) >= self.settings.otp_max_attempts:
            self._burn(key, rec)
            raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many wrong codes. Request a new one.")
        if len(code) != 6 or not hmac.compare_digest(rec["hash"], self._hash(email, code)):
            rec["attempts"] = rec.get("attempts", 0) + 1
            if rec["attempts"] >= self.settings.otp_max_attempts:
                self._burn(key, rec)
            else:
                self.store.put(key, rec)
            raise invalid
        self._burn(key, rec)  # single use
        return self.identity.uid_for_email(email)

    def _burn(self, key: str, rec: dict) -> None:
        # Keep send history (for rate limits) but drop the usable code.
        self.store.put(key, {k: v for k, v in rec.items() if k in ("sentAt", "hourStart", "hourCount")})


def make_pepper(settings: Settings) -> bytes:
    if settings.otp_pepper:
        return bytes.fromhex(settings.otp_pepper) if re.fullmatch(r"[0-9a-fA-F]{32,}", settings.otp_pepper) else settings.otp_pepper.encode()
    if settings.env != "dev":
        raise RuntimeError("OTP_PEPPER must be set outside dev")
    log.warning("OTP_PEPPER not set - using an ephemeral dev pepper (codes invalid after restart)")
    return secrets.token_bytes(32)
