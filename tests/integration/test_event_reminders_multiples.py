"""Up to three reminders per calendar event (live PostgreSQL).

The claim lock is (event, occurrence, offset): with a single offset, (event, occurrence) was
enough; with three, the first email would have blocked the other two. The worker's listing
carries the extra offsets.
"""

from __future__ import annotations

import uuid
from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta

import pytest
import pytest_asyncio
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncEngine, async_sessionmaker

from ghostcal.infrastructure.db import models

pytestmark = pytest.mark.integration


@pytest_asyncio.fixture
async def event(admin_engine: AsyncEngine) -> AsyncIterator[tuple[uuid.UUID, uuid.UUID]]:
    suffix = uuid.uuid4().hex[:8]
    maker = async_sessionmaker(admin_engine, expire_on_commit=False)
    async with maker() as s:
        org = models.Organization(name="O", slug=f"rap-{suffix}")
        user = models.User(email=f"r-{suffix}@example.test", name="R", timezone="UTC")
        s.add_all([org, user])
        await s.flush()
        calendar = models.Calendar(organization_id=org.id, owner_id=user.id, name="Personal")
        s.add(calendar)
        await s.flush()
        start = datetime.now(UTC) + timedelta(days=2)
        row = models.CalendarEvent(
            organization_id=org.id,
            owner_id=user.id,
            calendar_id=calendar.id,
            start_at=start,
            end_at=start + timedelta(hours=1),
            timezone="UTC",
            reminder_minutes=1440,
            extra_reminder_minutes=[60, 10],
        )
        s.add(row)
        await s.commit()
        ids = (org.id, row.id, user.id)
    try:
        yield ids[0], ids[1]
    finally:
        async with maker() as s:
            await s.execute(text("DELETE FROM organizations WHERE id = :o"), {"o": ids[0]})
            await s.execute(text("DELETE FROM users WHERE id = :u"), {"u": ids[2]})
            await s.commit()


async def test_each_offset_is_claimed_once(
    admin_engine: AsyncEngine, event: tuple[uuid.UUID, uuid.UUID]
) -> None:
    org, ev = event
    maker = async_sessionmaker(admin_engine)
    occurrence = datetime(2030, 1, 1, 9, tzinfo=UTC)
    claim = text("SELECT claim_calendar_event_reminder(:e, :o, :s, :m)")
    async with maker() as s:
        results = [
            (await s.execute(claim, {"e": ev, "o": org, "s": occurrence, "m": m})).scalar_one()
            for m in (1440, 60, 10, 60)
        ]
        await s.commit()
    assert results == [True, True, True, False]


async def test_the_listing_carries_the_extra_offsets(
    admin_engine: AsyncEngine, event: tuple[uuid.UUID, uuid.UUID]
) -> None:
    _, ev = event
    maker = async_sessionmaker(admin_engine)
    async with maker() as s:
        row = (
            await s.execute(
                text(
                    "SELECT reminder_minutes, extra_reminder_minutes "
                    "FROM reminder_calendar_events() WHERE event_id = :e"
                ),
                {"e": ev},
            )
        ).one()
    assert (row.reminder_minutes, list(row.extra_reminder_minutes)) == (1440, [60, 10])
