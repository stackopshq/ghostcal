"""Unit tests for calendar-event reminder dispatch (no DB): recurrence-aware, idempotent, ZK."""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta

from ghostcal.application.event_reminders import DueEvent, dispatch_event_reminders

ORG = uuid.uuid4()
EV = uuid.uuid4()


def _event() -> DueEvent:
    return DueEvent(
        event_id=EV,
        organization_id=ORG,
        owner_email="owner@example.com",
        owner_timezone="UTC",
        start_at=datetime(2026, 6, 1, 9, 0, tzinfo=UTC),  # Monday 09:00 UTC
        end_at=datetime(2026, 6, 1, 10, 0, tzinfo=UTC),
        timezone="UTC",
        rrule="FREQ=WEEKLY;BYDAY=MO",
        exdates=(),
        reminder_minutes=60,
    )


class FakeGateway:
    def __init__(self, events: list[DueEvent]) -> None:
        self._events = events
        self.claimed: set[tuple[uuid.UUID, datetime, int]] = set()

    async def due_events(self) -> list[DueEvent]:
        return self._events

    async def claim(
        self, event_id: uuid.UUID, organization_id: uuid.UUID, occ: datetime, minutes: int
    ) -> bool:
        key = (event_id, occ, minutes)
        if key in self.claimed:
            return False
        self.claimed.add(key)
        return True


class FakeMailer:
    def __init__(self) -> None:
        self.sent: list[dict[str, str]] = []

    async def send(self, *, to: str, subject: str, html: str, attachments: object = None) -> None:
        self.sent.append({"to": to, "subject": subject, "html": html})


async def test_reminder_fires_once_when_due_and_is_idempotent() -> None:
    gw = FakeGateway([_event()])
    mailer = FakeMailer()
    now = datetime(2026, 6, 1, 8, 2, tzinfo=UTC)  # reminder moment (08:00) just passed
    window = timedelta(minutes=5)

    sent = await dispatch_event_reminders(gw, mailer, now=now, scan_window=window)
    assert sent == 1
    assert mailer.sent[0]["to"] == "owner@example.com"
    assert "08:00" not in mailer.sent[0]["html"]  # email shows the *event* time, not the reminder
    # Zero-knowledge: the email never names the event.
    assert "encrypted" in mailer.sent[0]["html"].lower()

    # A second run with the same now claims nothing new.
    again = await dispatch_event_reminders(gw, mailer, now=now, scan_window=window)
    assert again == 0


async def test_reminder_not_sent_before_its_moment() -> None:
    gw = FakeGateway([_event()])
    mailer = FakeMailer()
    now = datetime(2026, 6, 1, 7, 0, tzinfo=UTC)  # before the 08:00 reminder moment
    sent = await dispatch_event_reminders(gw, mailer, now=now, scan_window=timedelta(minutes=5))
    assert sent == 0
    assert mailer.sent == []


async def test_each_reminder_of_an_event_fires_once() -> None:
    """Three reminders (1 day, 1 h, 10 min): each fires at its moment, once, and the claim of
    one does not block the others."""
    ev = _with(extra=(10, 1440))
    gw = FakeGateway([ev])
    mailer = FakeMailer()
    window = timedelta(minutes=5)
    monday = datetime(2026, 6, 1, tzinfo=UTC)
    moments = [
        monday - timedelta(days=1) + timedelta(hours=9, minutes=2),  # 1 day before
        monday + timedelta(hours=8, minutes=2),  # 1 h before
        monday + timedelta(hours=8, minutes=52),  # 10 min before
    ]
    for now in moments:
        assert await dispatch_event_reminders(gw, mailer, now=now, scan_window=window) == 1
        assert await dispatch_event_reminders(gw, mailer, now=now, scan_window=window) == 0
    assert len(mailer.sent) == 3


def test_offsets_drop_duplicates_and_keep_the_first() -> None:
    assert _with(extra=(60, 10)).offsets == (60, 10)
    assert _with(extra=(10, 10)).offsets == (60, 10)


def _with(extra: tuple[int, ...]) -> DueEvent:
    e = _event()
    return DueEvent(
        event_id=e.event_id,
        organization_id=e.organization_id,
        owner_email=e.owner_email,
        owner_timezone=e.owner_timezone,
        start_at=e.start_at,
        end_at=e.end_at,
        timezone=e.timezone,
        rrule=e.rrule,
        exdates=e.exdates,
        reminder_minutes=e.reminder_minutes,
        extra_reminder_minutes=extra,
    )
