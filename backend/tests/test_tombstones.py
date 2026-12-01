import pytest

from app.config import Settings
from app.tombstones import DAY, TombstoneCollector

NOW = 1_800_000_000.0


class MemTombstones:
    def __init__(self, data: dict[str, dict[str, float | None]], fail_for: str | None = None):
        self.data = data
        self.fail_for = fail_for
        self.deleted: list[tuple[str, str]] = []

    def users(self):
        return list(self.data)

    def tombstones(self, uid):
        if uid == self.fail_for:
            raise RuntimeError("boom")
        return list(self.data[uid].items())

    def delete(self, uid, record_id):
        self.deleted.append((uid, record_id))
        del self.data[uid][record_id]


def test_only_tombstones_older_than_ttl_are_removed():
    store = MemTombstones(
        {
            "alice": {"old": NOW - 200 * DAY, "fresh": NOW - 10 * DAY, "edge": NOW - 180 * DAY + 60},
            "bob": {"ancient": NOW - 400 * DAY, "no-time": None},
        }
    )
    result = TombstoneCollector(store, ttl_days=180, clock=lambda: NOW).run()
    assert result["tombstonesRemoved"] == 2
    assert sorted(store.deleted) == [("alice", "old"), ("bob", "ancient")]
    assert set(store.data["alice"]) == {"fresh", "edge"}
    assert "no-time" in store.data["bob"], "records without server time are left alone"


def test_one_failing_user_does_not_stop_the_sweep():
    store = MemTombstones({"broken": {}, "ok": {"old": NOW - 365 * DAY}}, fail_for="broken")
    result = TombstoneCollector(store, ttl_days=180, clock=lambda: NOW).run()
    assert result["tombstonesRemoved"] == 1


def test_ttl_has_a_safe_minimum():
    with pytest.raises(ValueError):
        TombstoneCollector(MemTombstones({}), ttl_days=7)


def test_ttl_stays_above_the_app_full_resync_threshold():
    # The app re-syncs fully after 150 days offline (kFullResyncAfter).
    assert Settings.model_fields["tombstone_ttl_days"].default > 150
