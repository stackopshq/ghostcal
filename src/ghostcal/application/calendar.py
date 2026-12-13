"""Calendar use cases: CRUD for calendars/events and the unified agenda read.

Framework-free. Persistence is a port (``CalendarRepository``); the recurrence math is the pure
domain engine. Event ``content`` is an opaque sealed blob — the server never reads it.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from datetime import datetime
from typing import Literal

from ghostcal.domain.calendar import RecurringEvent, expand

# Overall cap on agenda items returned in one read (defence-in-depth against expansion blow-up).
MAX_AGENDA_ITEMS = 5000


class CalendarError(Exception):
    pass


class CalendarNotFound(CalendarError):
    pass


class EventNotFound(CalendarError):
    pass


class CalendarForbidden(CalendarError):
    """The caller may not write to that calendar — it is not theirs, and not shared with edit."""


class DefaultCalendarUndeletable(CalendarError):
    """The default calendar cannot be deleted: it is where writes land when nothing else is chosen.

    Not a permission problem, so not a 403, and not a missing row, so not a 404. The calendar is
    there and it is theirs; what is refused is this particular verb on this particular row.
    """


@dataclass(frozen=True, slots=True)
class CalendarRecord:
    id: uuid.UUID
    name: str
    color: str
    is_default: bool
    # Set when this calendar belongs to another member and was shared with the viewer (read-only).
    is_shared: bool = False
    owner_name: str | None = None
    # For a shared calendar: whether the viewer may write to it, not merely read it.
    can_edit: bool = False


@dataclass(frozen=True, slots=True)
class ShareRecord:
    user_id: uuid.UUID
    name: str
    # A read-write share. The zero-knowledge property holds either way: both parties are org members
    # and already hold the org key, so an editor can unseal and re-seal exactly as the owner can.
    can_edit: bool = False


@dataclass(frozen=True, slots=True)
class EventInput:
    calendar_id: uuid.UUID
    start_at: datetime
    end_at: datetime
    timezone: str
    all_day: bool = False
    rrule: str | None = None
    exdates: tuple[str, ...] = ()
    content: str | None = None  # sealed blob
    reminder_minutes: int | None = None
    # The reminders after the first. None leaves the stored ones as they are: a client that
    # only knows ``reminder_minutes`` must not wipe what a newer one set.
    extra_reminder_minutes: tuple[int, ...] | None = ()


@dataclass(frozen=True, slots=True)
class EventRecord:
    id: uuid.UUID
    calendar_id: uuid.UUID
    start_at: datetime
    end_at: datetime
    timezone: str
    all_day: bool
    rrule: str | None
    exdates: tuple[str, ...]
    content: str | None
    reminder_minutes: int | None
    # True when this event comes from a calendar shared with the viewer (not theirs to edit).
    read_only: bool = False
    extra_reminder_minutes: tuple[int, ...] = ()

    @property
    def reminders(self) -> list[int]:
        if self.reminder_minutes is None:
            return []
        return list(dict.fromkeys((self.reminder_minutes, *self.extra_reminder_minutes)))


@dataclass(frozen=True, slots=True)
class BusyBlock:
    start_at: datetime
    end_at: datetime
    title: str | None  # cleartext label for bookings/external busy (None when unknown)
    # Which connected calendar this came from (external busy only). A member may have several, and
    # each is its own overlay — so the agenda has to say which, or they all collapse into one chip.
    connection_id: uuid.UUID | None = None
    # Who booked (bookings only). ``invitee_name`` is cleartext and legacy; a booking taken from
    # the public page seals the name into ``invitee_private``, which only the host can open.
    # Both are None for external busy, which knows of no invitee.
    invitee_name: str | None = None
    invitee_private: str | None = None


@dataclass(frozen=True, slots=True)
class SubEvent:
    subscription_id: uuid.UUID
    start_at: datetime
    end_at: datetime
    all_day: bool
    summary: str | None
    location: str | None = None
    description: str | None = None


@dataclass(frozen=True, slots=True)
class AgendaItem:
    source: str  # "event" | "booking" | "external" | "subscription"
    start: datetime
    end: datetime
    all_day: bool = False
    calendar_id: uuid.UUID | None = None
    event_id: uuid.UUID | None = None
    content: str | None = None  # sealed blob (events) — decrypted in the browser
    title: str | None = None  # cleartext label (bookings/external)
    read_only: bool = False  # event from a calendar shared with the viewer
    reminder_minutes: int | None = None  # minutes before start to alert (events only)
    reminders_minutes: tuple[int, ...] = ()  # every reminder, the first one included
    # Who booked (bookings only), so a row can say more than the event type's name.
    # ``invitee_private`` is a sealed box: the server carries it and cannot read it.
    invitee_name: str | None = None
    invitee_private: str | None = None
    # Cleartext details of a subscribed feed's event (room, teacher, notes); read-only.
    location: str | None = None
    description: str | None = None


class CalendarRepository:
    async def list_calendars(self, owner_id: uuid.UUID) -> list[CalendarRecord]:
        raise NotImplementedError

    async def ensure_default_calendar(self, owner_id: uuid.UUID, *, name: str) -> CalendarRecord:
        """Return the owner's default calendar, creating it on first use under `name`."""
        raise NotImplementedError

    async def create_calendar(
        self, owner_id: uuid.UUID, *, name: str, color: str
    ) -> CalendarRecord:
        raise NotImplementedError

    async def update_calendar(
        self,
        owner_id: uuid.UUID,
        calendar_id: uuid.UUID,
        *,
        name: str | None = None,
        color: str | None = None,
    ) -> bool:
        """Rename and/or recolour a calendar the owner owns. False if it is not theirs, or does not
        exist."""
        raise NotImplementedError

    async def delete_calendar(self, owner_id: uuid.UUID, calendar_id: uuid.UUID) -> bool:
        """Delete a calendar the owner owns, and everything that hangs off it.

        False if it is not theirs or does not exist. Raises if it is the default one — see
        [DefaultCalendarUndeletable]; the two outcomes are distinct and the caller must be able
        to tell them apart.
        """
        raise NotImplementedError

    async def share_calendar(
        self, owner_id: uuid.UUID, calendar_id: uuid.UUID, user_id: uuid.UUID, *, can_edit: bool
    ) -> bool:
        """Share the owner's calendar with another member. False if they don't own it."""
        raise NotImplementedError

    async def can_write(self, user_id: uuid.UUID, calendar_id: uuid.UUID) -> bool:
        """Whether the user may add to, change or remove from that calendar."""
        raise NotImplementedError

    async def unshare_calendar(
        self, owner_id: uuid.UUID, calendar_id: uuid.UUID, user_id: uuid.UUID
    ) -> bool:
        raise NotImplementedError

    async def list_shares(self, owner_id: uuid.UUID, calendar_id: uuid.UUID) -> list[ShareRecord]:
        raise NotImplementedError

    async def get_event(self, owner_id: uuid.UUID, event_id: uuid.UUID) -> EventRecord | None:
        raise NotImplementedError

    async def create_event(self, owner_id: uuid.UUID, data: EventInput) -> uuid.UUID:
        raise NotImplementedError

    async def update_event(
        self, owner_id: uuid.UUID, event_id: uuid.UUID, data: EventInput
    ) -> bool:
        raise NotImplementedError

    async def delete_event(self, owner_id: uuid.UUID, event_id: uuid.UUID) -> bool:
        raise NotImplementedError

    async def events_overlapping(
        self, owner_id: uuid.UUID, start: datetime, end: datetime
    ) -> list[EventRecord]:
        """Stored events that might have an occurrence in the window (recurring ones included)."""
        raise NotImplementedError

    async def bookings_in_range(
        self, owner_id: uuid.UUID, start: datetime, end: datetime
    ) -> list[BusyBlock]:
        raise NotImplementedError

    async def external_busy_in_range(
        self, owner_id: uuid.UUID, start: datetime, end: datetime
    ) -> list[BusyBlock]:
        raise NotImplementedError

    async def subscription_events_in_range(
        self, owner_id: uuid.UUID, start: datetime, end: datetime
    ) -> list[SubEvent]:
        raise NotImplementedError


Language = Literal["fr", "en"]

# The name the server gives the default calendar, in the language of the request that creates it.
# French stays the fallback: it is what every account created so far received.
DEFAULT_CALENDAR_NAMES: dict[Language, str] = {"fr": "Mon agenda", "en": "My calendar"}


async def list_calendars(
    repo: CalendarRepository, owner_id: uuid.UUID, language: Language = "fr"
) -> list[CalendarRecord]:
    calendars = await repo.list_calendars(owner_id)
    # Ensure the user has at least one calendar of their own (shared ones don't count). This is
    # where the default calendar is born — lazily, on the first authenticated listing, never at
    # sign-up — so the language of this request is the one it is named in. Nothing is stored:
    # only the name is, and it can be changed afterwards.
    if not any(not c.is_shared for c in calendars):
        default = await repo.ensure_default_calendar(
            owner_id, name=DEFAULT_CALENDAR_NAMES[language]
        )
        return [default, *calendars]
    return calendars


async def update_calendar(
    repo: CalendarRepository,
    owner_id: uuid.UUID,
    calendar_id: uuid.UUID,
    *,
    name: str | None = None,
    color: str | None = None,
) -> None:
    """Rename and/or recolour a calendar after it exists. A field left as None is not touched.

    Both could only be chosen at creation, so the sole fix was to delete the calendar — which takes
    its events with it. The colour is how its owner tells two overlays apart at a glance; the name
    is what they read, and the default calendar's name is chosen by the server, in French.

    Ownership is enforced in the repository's WHERE clause rather than by reading the row first: a
    check followed by a write is two statements another request can slip between.
    """
    if not await repo.update_calendar(owner_id, calendar_id, name=name, color=color):
        raise CalendarNotFound(str(calendar_id))


async def delete_calendar(
    repo: CalendarRepository, owner_id: uuid.UUID, calendar_id: uuid.UUID
) -> None:
    """Delete a calendar, **and its events with it**.

    ─── What goes, and why it is not a choice made here ───

    Every table that points at ``calendars.id`` does so with ``ON DELETE CASCADE``: the events, the
    shares, the booking links, the reminders. Removing the row removes them, in one statement, in
    the database. Deleting them from the application instead would be several statements with a
    window between, and a crash in that window would leave a calendar whose events are gone.

    The events are **destroyed, not moved**. Moving them to the default calendar was the other
    candidate and it was rejected: the server cannot read them — the content is sealed — so it
    cannot tell a years-old appointment from tomorrow's, and a silent flood of hundreds of events
    into the one calendar someone actually looks at is worse than a deletion they asked for.

    There is **no bin**. Events deleted one by one land in the trash; a calendar deleted whole does
    not. That asymmetry is real and the interface has to say so before it asks for confirmation —
    the cost of not saying it is a product GhostPass already paid for on team collections.

    ─── The shared case ───

    A calendar shared with other members disappears for them too. That is the owner's call to make:
    they created it, they hold it, and a share is a view onto their row rather than a copy of it.
    What the client owes them is to say how many people are about to lose it.

    ─── The default calendar ───

    Refused outright. It is where a write lands when the client names no calendar, and
    ``ensure_default_calendar`` would create another one on the next read — so deleting it would
    destroy a year of events to produce an empty calendar with the same job and a different name.
    """
    if not await repo.delete_calendar(owner_id, calendar_id):
        raise CalendarNotFound(str(calendar_id))


async def share_calendar(
    repo: CalendarRepository,
    owner_id: uuid.UUID,
    calendar_id: uuid.UUID,
    user_id: uuid.UUID,
    *,
    can_edit: bool = False,
) -> None:
    if not await repo.share_calendar(owner_id, calendar_id, user_id, can_edit=can_edit):
        raise CalendarNotFound(str(calendar_id))


async def unshare_calendar(
    repo: CalendarRepository, owner_id: uuid.UUID, calendar_id: uuid.UUID, user_id: uuid.UUID
) -> None:
    if not await repo.unshare_calendar(owner_id, calendar_id, user_id):
        raise CalendarNotFound(str(calendar_id))


async def list_shares(
    repo: CalendarRepository, owner_id: uuid.UUID, calendar_id: uuid.UUID
) -> list[ShareRecord]:
    return await repo.list_shares(owner_id, calendar_id)


async def get_event(
    repo: CalendarRepository, owner_id: uuid.UUID, event_id: uuid.UUID
) -> EventRecord:
    event = await repo.get_event(owner_id, event_id)
    if event is None:
        raise EventNotFound(str(event_id))
    return event


async def create_event(
    repo: CalendarRepository, owner_id: uuid.UUID, data: EventInput
) -> uuid.UUID:
    if data.end_at < data.start_at:
        raise CalendarError("end_at must not be before start_at")
    # Nothing checked this before: the calendar id came straight off the request, so a member could
    # drop an event onto a colleague's calendar. RLS scopes to the organization and stops there.
    if not await repo.can_write(owner_id, data.calendar_id):
        raise CalendarForbidden(str(data.calendar_id))
    return await repo.create_event(owner_id, data)


async def update_event(
    repo: CalendarRepository, owner_id: uuid.UUID, event_id: uuid.UUID, data: EventInput
) -> None:
    if data.end_at < data.start_at:
        raise CalendarError("end_at must not be before start_at")
    if not await repo.can_write(owner_id, data.calendar_id):
        raise CalendarForbidden(str(data.calendar_id))
    if not await repo.update_event(owner_id, event_id, data):
        raise EventNotFound(str(event_id))


async def delete_event(repo: CalendarRepository, owner_id: uuid.UUID, event_id: uuid.UUID) -> None:
    if not await repo.delete_event(owner_id, event_id):
        raise EventNotFound(str(event_id))


def _to_recurring(e: EventRecord) -> RecurringEvent:
    exdates = tuple(datetime.fromisoformat(x) for x in e.exdates)
    return RecurringEvent(
        id=str(e.id),
        start_at=e.start_at,
        end_at=e.end_at,
        timezone=e.timezone,
        all_day=e.all_day,
        rrule=e.rrule,
        exdates=exdates,
    )


async def get_agenda(
    repo: CalendarRepository, owner_id: uuid.UUID, start: datetime, end: datetime
) -> list[AgendaItem]:
    """The owner's unified agenda over ``[start, end)``: events + bookings + external busy."""
    items: list[AgendaItem] = []

    events = await repo.events_overlapping(owner_id, start, end)
    by_id = {str(e.id): e for e in events}
    for e in events:
        if len(items) >= MAX_AGENDA_ITEMS:
            break
        for occ in expand(_to_recurring(e), start, end):
            src = by_id[occ.event_id]
            items.append(
                AgendaItem(
                    source="event",
                    start=occ.start,
                    end=occ.end,
                    all_day=occ.all_day,
                    calendar_id=src.calendar_id,
                    event_id=src.id,
                    content=src.content,
                    read_only=src.read_only,
                    reminder_minutes=src.reminder_minutes,
                    reminders_minutes=tuple(src.reminders),
                )
            )

    for b in await repo.bookings_in_range(owner_id, start, end):
        items.append(
            AgendaItem(
                source="booking",
                start=b.start_at,
                end=b.end_at,
                title=b.title,
                invitee_name=b.invitee_name,
                invitee_private=b.invitee_private,
            )
        )
    for b in await repo.external_busy_in_range(owner_id, start, end):
        items.append(
            AgendaItem(
                source="external",
                start=b.start_at,
                end=b.end_at,
                title=b.title,
                # Same convention subscriptions already use: calendar_id carries the *source* id, so
                # the frontend colours and toggles each connected account on its own.
                calendar_id=b.connection_id,
            )
        )
    for se in await repo.subscription_events_in_range(owner_id, start, end):
        items.append(
            AgendaItem(
                source="subscription",
                start=se.start_at,
                end=se.end_at,
                all_day=se.all_day,
                calendar_id=se.subscription_id,  # frontend colours/toggles it like a calendar
                title=se.summary,
                read_only=True,
                location=se.location,
                description=se.description,
            )
        )

    return sorted(items, key=lambda i: i.start)


# Re-exported for the route layer's type hints.
__all__ = [
    "AgendaItem",
    "BusyBlock",
    "CalendarError",
    "CalendarNotFound",
    "CalendarRecord",
    "CalendarRepository",
    "EventInput",
    "EventNotFound",
    "EventRecord",
    "ShareRecord",
    "create_event",
    "delete_event",
    "get_agenda",
    "get_event",
    "list_calendars",
    "list_shares",
    "share_calendar",
    "unshare_calendar",
    "update_event",
]
