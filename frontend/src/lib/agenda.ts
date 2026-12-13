// Calendar (zero-knowledge personal calendar) API client. Event content is sealed client-side; the
// server only ever sees ciphertext and cleartext scheduling fields. See ADR-0004.

import { authedFetch } from "@/lib/auth";

export type CalendarRec = {
  id: string;
  name: string;
  color: string;
  is_default: boolean;
  is_shared: boolean;
  owner_name: string | null;
  /** Whether the viewer may write to it. Always true for a calendar they own. */
  can_edit: boolean;
  /** The connected CalDAV calendar this one publishes to, if any. */
  push_connection_id: string | null;
};

export type Share = {
  user_id: string;
  name: string;
  /** A read-write share: they may add to, change and remove from the calendar, not merely read it. */
  can_edit: boolean;
};

export type AgendaItem = {
  source: "event" | "booking" | "external" | "subscription";
  start: string;
  end: string;
  all_day: boolean;
  calendar_id: string | null;
  event_id: string | null;
  content: string | null; // sealed blob (events)
  title: string | null; // cleartext label (bookings/external)
  read_only: boolean;
  reminder_minutes: number | null; // minutes before start to alert (events only)
  reminders_minutes?: number[]; // every reminder (up to three), the first one included
  // Details of a subscribed feed's event (room, teacher, notes), shown read-only.
  location?: string | null;
  description?: string | null;
};

export type EventInput = {
  calendar_id: string;
  start_at: string;
  end_at: string;
  timezone: string;
  all_day?: boolean;
  rrule?: string | null;
  exdates?: string[];
  content?: string | null;
  reminder_minutes?: number | null;
  // Up to three. Sent, it wins over `reminder_minutes`; left out, the server keeps the
  // reminders after the first as they are.
  reminders_minutes?: number[];
};

export type EventDetail = {
  id: string;
  calendar_id: string;
  start_at: string;
  end_at: string;
  timezone: string;
  all_day: boolean;
  rrule: string | null;
  exdates: string[];
  content: string | null;
  reminder_minutes: number | null;
  reminders_minutes?: number[];
};

/** Every reminder of an event or agenda line, whichever the server sent. */
export function remindersOf(e: {
  reminder_minutes: number | null;
  reminders_minutes?: number[];
}): number[] {
  if (e.reminders_minutes) return e.reminders_minutes;
  return e.reminder_minutes == null ? [] : [e.reminder_minutes];
}

export function listCalendars(): Promise<CalendarRec[]> {
  return authedFetch<CalendarRec[]>("/v1/me/calendars");
}

export function createCalendar(
  name: string,
  color: string,
): Promise<CalendarRec> {
  return authedFetch<CalendarRec>("/v1/me/calendars", {
    method: "POST",
    body: JSON.stringify({ name, color }),
  });
}

export function getAgenda(from: string, to: string): Promise<AgendaItem[]> {
  const qs = new URLSearchParams({ from, to });
  return authedFetch<AgendaItem[]>(`/v1/me/calendar/agenda?${qs}`);
}

export function createEvent(body: EventInput): Promise<{ id: string }> {
  return authedFetch<{ id: string }>("/v1/me/calendar/events", {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export function getEvent(id: string): Promise<EventDetail> {
  return authedFetch<EventDetail>(`/v1/me/calendar/events/${id}`);
}

export function updateEvent(id: string, body: EventInput): Promise<void> {
  return authedFetch<void>(`/v1/me/calendar/events/${id}`, {
    method: "PUT",
    body: JSON.stringify(body),
  });
}

export function deleteEvent(id: string): Promise<void> {
  return authedFetch<void>(`/v1/me/calendar/events/${id}`, {
    method: "DELETE",
  });
}

/**
 * Recolour a calendar that already exists.
 *
 * PATCH, and the body carries only the colour: the calendar's name and sharing are none of this
 * call's business, and a body that restates them is a body that can blank them by omission.
 */
export function setCalendarColor(calendarId: string, color: string): Promise<void> {
  return authedFetch<void>(`/v1/me/calendars/${calendarId}`, {
    method: "PATCH",
    body: JSON.stringify({ color }),
  });
}

/**
 * Rename one of your own calendars. Same PATCH as the colour, carrying only the name: the default
 * calendar is named by the server, in French, and this is the only way to change it.
 */
export function renameCalendar(calendarId: string, name: string): Promise<void> {
  return authedFetch<void>(`/v1/me/calendars/${calendarId}`, {
    method: "PATCH",
    body: JSON.stringify({ name: name.trim() }),
  });
}

export function listShares(calendarId: string): Promise<Share[]> {
  return authedFetch<Share[]>(`/v1/me/calendars/${calendarId}/shares`);
}

/**
 * Share a calendar with a colleague, read-only or read-write.
 *
 * Re-posting an existing share is how the owner changes their mind about which — the server upserts,
 * so a downgrade takes effect rather than silently doing nothing.
 *
 * Zero-knowledge holds either way: both are members of the same org and already hold the org key, so
 * an editor unseals and re-seals exactly as the owner does. The server sees ciphertext throughout.
 */
export function shareCalendar(
  calendarId: string,
  userId: string,
  canEdit = false,
): Promise<void> {
  return authedFetch<void>(`/v1/me/calendars/${calendarId}/shares`, {
    method: "POST",
    body: JSON.stringify({ user_id: userId, can_edit: canEdit }),
  });
}

export function unshareCalendar(
  calendarId: string,
  userId: string,
): Promise<void> {
  return authedFetch<void>(`/v1/me/calendars/${calendarId}/shares/${userId}`, {
    method: "DELETE",
  });
}

// --- Event attendees (personal-calendar invitations) -----------------------------------------

export type Attendee = {
  id: string;
  email: string;
  name: string | null;
  status: "needs_action" | "accepted" | "declined" | "tentative";
};

export function listAttendees(eventId: string): Promise<Attendee[]> {
  return authedFetch<Attendee[]>(`/v1/me/calendar/events/${eventId}/attendees`);
}

export function addAttendee(
  eventId: string,
  email: string,
  name: string | null,
): Promise<{ id: string; email: string; token: string }> {
  return authedFetch(`/v1/me/calendar/events/${eventId}/attendees`, {
    method: "POST",
    body: JSON.stringify({ email, name }),
  });
}

export function removeAttendee(
  eventId: string,
  attendeeId: string,
): Promise<void> {
  return authedFetch<void>(
    `/v1/me/calendar/events/${eventId}/attendees/${attendeeId}`,
    {
      method: "DELETE",
    },
  );
}

// Send the invitation email. Cleartext title/location come from the browser (decrypted here) and
// are used only to build the ICS email — the server never stores them.
export function sendInvitation(
  eventId: string,
  body: {
    email: string;
    token: string;
    title: string;
    location: string;
    organizer_name: string;
    start_at: string;
    end_at: string;
    all_day: boolean;
  },
): Promise<{ status: string }> {
  return authedFetch(`/v1/me/calendar/events/${eventId}/invite`, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

// --- Public RSVP (no auth) -------------------------------------------------------------------

export type InvitePreview = {
  start_at: string;
  end_at: string;
  timezone: string;
  all_day: boolean;
  status: string;
};

export async function getEventInvite(
  token: string,
): Promise<InvitePreview | null> {
  const res = await fetch(`/api/v1/invitations/event/${token}`, {
    cache: "no-store",
  });
  if (!res.ok) return null;
  return (await res.json()) as InvitePreview;
}

export async function respondEventInvite(
  token: string,
  status: string,
): Promise<boolean> {
  const res = await fetch(`/api/v1/invitations/event/${token}/respond`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ status }),
  });
  return res.ok;
}
