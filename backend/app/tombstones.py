"""Garbage collection of sync tombstones.

Deleting an item leaves a tombstone record (``deleted: true``, no payload) so
the deletion reaches every device. Tombstones older than
``tombstone_ttl_days`` are removed. Clients that have not pulled for longer
than that (minus a margin; see ``kFullResyncAfter`` in the app's sync engine)
do a full re-sync and drop records the server no longer has, so nothing is
resurrected.
"""

from __future__ import annotations

import logging
import time
from datetime import datetime, timezone
from typing import Iterable, Protocol

log = logging.getLogger("citadel.tombstones")

DAY = 86_400


class TombstoneStore(Protocol):
    def users(self) -> Iterable[str]: ...
    def tombstones(self, uid: str) -> Iterable[tuple[str, float | None]]:
        """(record id, server updatedAt as unix seconds) for deleted records."""
        ...
    def delete(self, uid: str, record_id: str) -> None: ...


class FirestoreTombstoneStore:
    def __init__(self) -> None:
        from firebase_admin import firestore

        self._db = firestore.client()

    def users(self) -> Iterable[str]:
        # The root user doc holds no fields, so iterate references (this
        # includes "missing" parents that only have subcollections).
        for ref in self._db.collection("users").list_documents():
            yield ref.id

    def tombstones(self, uid: str) -> Iterable[tuple[str, float | None]]:
        from google.cloud.firestore_v1.base_query import FieldFilter

        q = (
            self._db.collection("users")
            .document(uid)
            .collection("records")
            .where(filter=FieldFilter("deleted", "==", True))
            .select(["updatedAt"])
        )
        for snap in q.stream():
            ts = snap.get("updatedAt")
            yield snap.id, ts.timestamp() if isinstance(ts, datetime) else None

    def delete(self, uid: str, record_id: str) -> None:
        self._db.collection("users").document(uid).collection("records").document(record_id).delete()


class TombstoneCollector:
    def __init__(self, store: TombstoneStore, ttl_days: int, clock=time.time) -> None:
        if ttl_days < 30:
            raise ValueError("tombstone TTL must be at least 30 days")
        self.store = store
        self.ttl_days = ttl_days
        self.clock = clock

    def run(self) -> dict:
        cutoff = self.clock() - self.ttl_days * DAY
        removed = 0
        for uid in self.store.users():
            try:
                for record_id, updated_at in self.store.tombstones(uid):
                    # No timestamp: written before server time existed - leave it.
                    if updated_at is not None and updated_at < cutoff:
                        self.store.delete(uid, record_id)
                        removed += 1
            except Exception as exc:  # noqa: BLE001 - keep going for other users
                log.error("tombstone sweep failed uid=%s: %s", uid, type(exc).__name__)
        return {"tombstonesRemoved": removed, "cutoff": datetime.fromtimestamp(cutoff, timezone.utc).date().isoformat()}
