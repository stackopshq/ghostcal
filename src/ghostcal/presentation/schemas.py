"""Request/response models for the HTTP API."""

from __future__ import annotations

import re
import uuid
from datetime import date, datetime, time
from typing import Annotated, Literal
from zoneinfo import available_timezones

from pydantic import BaseModel, EmailStr, Field, field_validator, model_validator

from ghostcal.application.passwords import MIN_PASSWORD_LENGTH
from ghostcal.application.retention import MAX_RETENTION_DAYS, MIN_RETENTION_DAYS

_TIMEZONES = available_timezones()
# RRULE frequencies finer than daily can expand to enormous occurrence counts — reject them.
_BLOCKED_FREQS = ("SECONDLY", "MINUTELY", "HOURLY")


def _validate_timezone(value: str) -> str:
    if value not in _TIMEZONES:
        raise ValueError("unknown IANA timezone")
    return value


def _validate_rrule(value: str | None) -> str | None:
    if value is None:
        return None
    upper = value.upper()
    if any(f"FREQ={f}" in upper for f in _BLOCKED_FREQS):
        raise ValueError("sub-daily recurrence frequencies are not allowed")
    return value


def _validate_iso_datetimes(values: list[str]) -> list[str]:
    for v in values:
        try:
            datetime.fromisoformat(v)
        except ValueError as exc:
            raise ValueError(f"invalid ISO datetime in exdates: {v}") from exc
    return values


def _validate_http_url(value: str | None) -> str | None:
    if value is None:
        return None
    if not (value.startswith("http://") or value.startswith("https://")):
        raise ValueError("url must be an http(s) URL")
    return value


def _validate_optional_color(value: str | None) -> str | None:
    """`None` means "leave it alone" on a PATCH; anything else must be a real colour."""
    return None if value is None else _validate_color(value)


_HEX_COLOUR = re.compile(r"\A#[0-9a-fA-F]{6}\Z")


def _validate_color(value: str) -> str:
    """A calendar colour is a six-digit hex triple, and nothing else.

    `max_length=20` was the only guard, so any string reached the database and came back out into
    a `style` attribute on every calendar row. React renders that as a CSS property value rather
    than markup, so it was never an injection — but "any 20 characters" is a contract nobody can
    rely on, and the front end already offers a fixed palette. Pinning the shape here is what lets
    the colour be *edited* without each caller inventing its own check.
    """
    value = value.strip()
    if not _HEX_COLOUR.match(value):
        raise ValueError("color must be a #rrggbb hex value")
    return value.lower()


def _validate_feed_url(value: str | None) -> str | None:
    """Comme `_validate_http_url`, mais tolère ce que les agendas donnent vraiment.

    Apple, Google et Outlook ne proposent pas d'URL `https://` pour un
    calendrier partagé : leur bouton de partage produit un lien **`webcal://`**,
    un schéma qui n'a jamais existé ailleurs que dans les clients de bureau et
    qui désigne exactement la même ressource en HTTPS. Coller ce que le
    fournisseur donne était donc refusé, avec un message qui parlait de flux
    injoignable — alors que le flux répond, et que seul le préfixe gênait.

    Les espaces sont retirés parce qu'un copier-coller depuis une feuille de
    partage en ramène régulièrement un en fin de chaîne, invisible à l'œil.
    """
    if value is None:
        return None
    value = value.strip()
    if value.startswith("webcal://"):
        value = "https://" + value[len("webcal://") :]
    return _validate_http_url(value)


class ZkKeyMaterialIn(BaseModel):
    """Zero-knowledge key material generated in the browser at sign-up (all base64). See ADR-0002.

    The server stores these verbatim and can derive nothing from them — no private key, no
    password- or recovery-derived key ever reaches it.
    """

    public_key: str = Field(min_length=1, max_length=2048)
    wrapped_private_key: str = Field(min_length=1, max_length=2048)
    wrap_salt: str = Field(min_length=1, max_length=512)
    recovery_wrapped_private_key: str = Field(min_length=1, max_length=2048)
    recovery_salt: str = Field(min_length=1, max_length=512)


class RegisterIn(BaseModel):
    email: EmailStr
    name: str = Field(min_length=1, max_length=200)
    password: str = Field(min_length=MIN_PASSWORD_LENGTH, max_length=200)
    zk_keys: ZkKeyMaterialIn
    # Only read while the instance has no account and GHOSTCAL_BOOTSTRAP_TOKEN is set; ignored
    # otherwise, so every existing client keeps working without sending it. Bounded so an
    # oversized value fails validation rather than reaching the comparison.
    bootstrap_token: str | None = Field(default=None, max_length=512)


class ZkKeysOut(BaseModel):
    """One generation of one org key. The browser receives every generation it holds, newest first:
    a sealed blob carries no key id, so it opens by trying the current key and falling back."""

    organization_id: uuid.UUID
    public_key: str
    generation: int = 0
    sealed_org_key: str | None = None
    wrapped_private_key: str | None = None
    wrap_salt: str | None = None
    recovery_wrapped_private_key: str | None = None
    recovery_salt: str | None = None


class SealedMemberKeyIn(BaseModel):
    """The new org private key, sealed to one member's public key. Opaque to the server."""

    user_id: uuid.UUID
    sealed_org_key: str = Field(min_length=1, max_length=4096)


class RotateKeyIn(BaseModel):
    """A rotation, minted in the admin's browser (ADR-0007).

    The server cannot verify the crypto. It verifies that the rotation is complete and closed: every
    current member provided for, and nobody else slipped in.
    """

    public_key: str = Field(min_length=1, max_length=2048)
    member_keys: list[SealedMemberKeyIn] = Field(min_length=1, max_length=500)


class RotateKeyOut(BaseModel):
    generation: int


class ZkRewrapIn(BaseModel):
    organization_id: uuid.UUID
    wrapped_private_key: str = Field(min_length=1, max_length=2048)
    wrap_salt: str = Field(min_length=1, max_length=512)


class ForgotPasswordIn(BaseModel):
    email: EmailStr


class ResendVerificationIn(BaseModel):
    """Même forme que `ForgotPasswordIn`, et pourtant un type à part : une route que
    l'OpenAPI décrit doit se lire sans avoir à deviner laquelle des deux on appelle."""

    email: EmailStr


class ResetPasswordIn(BaseModel):
    """A new password and the key envelopes that go with it, in one request.

    The envelopes are required. The server cannot re-wrap anything itself — it never sees a private
    key — so a reset that set only the password would leave a working login in front of a calendar
    nothing can open. Splitting it in two requests would put that state in the gap between them.
    """

    token: str = Field(min_length=1, max_length=512)
    new_password: str = Field(min_length=MIN_PASSWORD_LENGTH, max_length=256)
    envelopes: list[ZkRewrapIn] = Field(default_factory=list, max_length=50)


class VerifyEmailIn(BaseModel):
    token: str = Field(min_length=1)


class LoginIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=200)
    # Six chiffres (TOTP) ou un code de récupération. Absent au premier appel :
    # le client ne sait pas encore si le compte en demande un, et c'est la
    # réponse 401 `mfa_required` qui le lui apprend.
    totp_code: str | None = Field(default=None, max_length=32)


class TwoFactorStatusOut(BaseModel):
    enabled: bool
    pending: bool
    recovery_codes_remaining: int


class TwoFactorSetupIn(BaseModel):
    """Le mot de passe est redemandé : démarrer un enrôlement remet le secret à zéro."""

    password: str = Field(min_length=1, max_length=200)


class TwoFactorSetupOut(BaseModel):
    secret: str
    otpauth_uri: str


class TwoFactorCodeIn(BaseModel):
    code: str = Field(min_length=1, max_length=32)


class TwoFactorDisableIn(BaseModel):
    password: str = Field(min_length=1, max_length=200)
    code: str = Field(min_length=1, max_length=32)


class RecoveryCodesOut(BaseModel):
    """Les codes en clair. Rendus une seule fois — seules leurs empreintes sont gardées."""

    recovery_codes: list[str]


class RefreshIn(BaseModel):
    refresh_token: str = Field(min_length=1)


class TokenOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str
    expires_in: int


class UserOut(BaseModel):
    id: uuid.UUID
    email: str
    name: str
    email_verified: bool
    # False for an SSO-only account. Account deletion asks such an account to confirm with its email
    # address alone — there is no password to re-enter, and offering the field would be nonsense.
    has_password: bool
    # Listed in GHOSTCAL_ADMIN_EMAILS: the client shows the Administration entry. Only that; every
    # /v1/admin route checks again.
    is_instance_admin: bool = False
    # The personal booking page is /u/{booking_handle}: the link the apps share.
    booking_handle: str | None = None


class AdminAccountOut(BaseModel):
    """One account in the administration view. Metadata only: nothing sealed, no secret."""

    id: uuid.UUID
    email: str
    name: str
    created_at: datetime
    email_verified: bool
    last_login_at: datetime | None
    two_factor_enabled: bool
    suspended_at: datetime | None
    is_admin: bool


class RegistrationOut(BaseModel):
    open: bool
    # Pinned by GHOSTCAL_REGISTRATION: the view shows the state without a button.
    fixed: bool


class RegistrationIn(BaseModel):
    open: bool


class AdminAccountDeleteIn(BaseModel):
    """The account's address, typed back. The administrator has no password to give."""

    email_confirmation: str = Field(min_length=1, max_length=320)


class ProfileOut(BaseModel):
    id: uuid.UUID
    email: str
    name: str
    timezone: str
    email_verified: bool
    avatar_url: str | None = None
    # `None` = aucun avatar téléversé. L'écran s'en sert pour savoir s'il affiche
    # l'image ou les initiales, et comme empreinte de cache sur l'URL de l'image.
    avatar_updated_at: datetime | None = None


class ProfileUpdateIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    timezone: str = Field(min_length=1, max_length=64)
    avatar_url: str | None = Field(default=None, max_length=2048)

    _v_tz = field_validator("timezone")(_validate_timezone)
    _v_avatar = field_validator("avatar_url")(_validate_http_url)


class PasswordChangeIn(BaseModel):
    current_password: str = Field(min_length=1, max_length=200)
    new_password: str = Field(min_length=MIN_PASSWORD_LENGTH, max_length=200)


class UserKeypairIn(BaseModel):
    """The user's own keypair, generated in their browser (ADR-0007). All base64.

    The server stores these verbatim and can derive nothing from them: the private key arrives
    already wrapped under a key derived from the user's password, which never reaches us.
    """

    public_key: str = Field(min_length=1, max_length=2048)
    wrapped_private_key: str = Field(min_length=1, max_length=2048)
    wrap_salt: str = Field(min_length=1, max_length=512)


class UserKeypairRewrapIn(BaseModel):
    """The SAME keypair in a new envelope, after a password change.

    `public_key` is not a field to be written — it is the caller stating which keypair it holds, and
    the server matches it. A mismatch means this browser is re-wrapping something other than what is
    stored, and the write is refused rather than applied to whatever is there.
    """

    public_key: str = Field(min_length=1, max_length=2048)
    wrapped_private_key: str = Field(min_length=1, max_length=2048)
    wrap_salt: str = Field(min_length=1, max_length=512)


class UserKeypairOut(BaseModel):
    public_key: str
    wrapped_private_key: str
    wrap_salt: str


class MemberPublicKeyOut(BaseModel):
    """A fellow member's public key — what a rotating admin seals the new org key to.

    ``public_key`` is None for a member who has not logged in since keypairs shipped. An org cannot
    rotate past them: sealing the new key to nothing would lock them out of their own org's data.
    """

    user_id: uuid.UUID
    name: str
    email: str
    public_key: str | None


class SealedRecordOut(BaseModel):
    """A record still sealed under a retired key. ``sealed`` is ciphertext; only the browser
    can open it."""

    kind: Literal["booking", "event", "task"]
    id: uuid.UUID
    sealed: str


class BacklogOut(BaseModel):
    """How much of the org's encrypted history is still sealed under a retired key (ADR-0007).

    ``remaining == 0`` is the moment a rotation is actually finished: from there, the old key opens
    nothing at all.
    """

    generation: int
    remaining: int


class ResealedRecordIn(BaseModel):
    kind: Literal["booking", "event", "task"]
    id: uuid.UUID
    sealed: str = Field(min_length=1, max_length=65536)


class ResealIn(BaseModel):
    """A batch of records re-sealed in the browser to the current key.

    ``generation`` is the one the caller sealed to. If the org has rotated again since, these blobs
    are stale and writing them would stamp them as current and quietly strand them — so a mismatch
    is refused, not written.
    """

    generation: int
    records: list[ResealedRecordIn] = Field(min_length=1, max_length=200)


class ResealOut(BaseModel):
    applied: int
    remaining: int


class RetentionOut(BaseModel):
    """The organization's booking retention window. ``None`` = keep forever (the default)."""

    booking_retention_days: int | None


class RetentionIn(BaseModel):
    """Set the retention window. ``None`` clears it (keep forever).

    The floor is not a formality: the purge is irreversible, so the bound is enforced here, in the
    application service, and by a database check constraint. See ADR-0006.
    """

    booking_retention_days: int | None = Field(
        default=None, ge=MIN_RETENTION_DAYS, le=MAX_RETENTION_DAYS
    )


class AccountDeleteIn(BaseModel):
    """Confirmation of an irreversible erasure (ADR-0006).

    The address is always typed back — it is the only confirmation an SSO-only account can give,
    since it has no password. Accounts that do have a password must also supply it.
    """

    email_confirmation: str = Field(min_length=1, max_length=320)
    password: str | None = Field(default=None, max_length=200)


RoleName = Literal["owner", "admin", "member"]


class OrgMembershipOut(BaseModel):
    id: uuid.UUID
    name: str
    slug: str
    role: str


class MemberOut(BaseModel):
    user_id: uuid.UUID
    name: str
    email: str
    role: str
    joined_at: datetime


class InvitationOut(BaseModel):
    id: uuid.UUID
    email: str
    role: str
    created_at: datetime
    expires_at: datetime
    # The plaintext token, returned only when an invitation is created, so the inviter's browser can
    # build the secure accept link with the decryption-key fragment. Never set on listings.
    token: str | None = None


class InviteIn(BaseModel):
    email: EmailStr
    role: RoleName = "member"
    # The org private key sealed under the link-fragment grant key (zero-knowledge team sharing).
    wrapped_org_key: str | None = Field(default=None, max_length=4096)


class RoleUpdateIn(BaseModel):
    role: RoleName


class InvitationPreviewOut(BaseModel):
    organization_id: uuid.UUID
    organization_name: str
    email: str
    role: str
    wrapped_org_key: str | None = None


class StoreMemberKeyIn(BaseModel):
    organization_id: uuid.UUID
    wrapped_private_key: str = Field(min_length=1, max_length=2048)
    wrap_salt: str = Field(min_length=1, max_length=512)


class AcceptInvitationOut(BaseModel):
    organization_id: uuid.UUID


class PollCreateIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    duration_min: int = Field(gt=0, le=1440)
    location_type: str = "google_meet"
    option_starts: list[datetime] = Field(min_length=2, max_length=25)


class PollOptionOut(BaseModel):
    id: uuid.UUID
    start_at: datetime
    end_at: datetime
    votes: int


class VoterOut(BaseModel):
    name: str
    email: str
    option_ids: list[uuid.UUID]


class PollOut(BaseModel):
    id: uuid.UUID
    slug: str
    title: str
    duration_min: int
    location_type: str
    status: str
    owner_name: str
    finalized_option_id: uuid.UUID | None
    options: list[PollOptionOut]
    voters: list[VoterOut] = Field(default_factory=list)


class PublicPollOut(BaseModel):
    slug: str
    title: str
    duration_min: int
    location_type: str
    status: str
    owner_name: str
    finalized_option_id: uuid.UUID | None
    options: list[PollOptionOut]


class PollSummaryOut(BaseModel):
    id: uuid.UUID
    slug: str
    title: str
    status: str
    option_count: int
    vote_count: int


class VoteIn(BaseModel):
    voter_name: str = Field(min_length=1, max_length=200)
    voter_email: EmailStr
    option_ids: list[uuid.UUID] = Field(min_length=1, max_length=25)


class FinalizeIn(BaseModel):
    option_id: uuid.UUID


class WebhookCreateIn(BaseModel):
    url: str = Field(min_length=1, max_length=2048)
    event_types: list[str] = Field(min_length=1, max_length=20)


class WebhookOut(BaseModel):
    id: uuid.UUID
    url: str
    event_types: list[str]
    active: bool
    created_at: datetime


class WebhookCreatedOut(BaseModel):
    id: uuid.UUID
    url: str
    event_types: list[str]
    secret: str


class EventTypeCountOut(BaseModel):
    title: str
    count: int


class DayCountOut(BaseModel):
    day: str
    count: int


class AnalyticsOut(BaseModel):
    total_bookings: int
    upcoming_bookings: int
    bookings_last_30_days: int
    cancellations_last_30_days: int
    by_event_type: list[EventTypeCountOut]
    daily: list[DayCountOut]


class RegisteredOut(BaseModel):
    user_id: uuid.UUID


class RuleSchema(BaseModel):
    weekday: int = Field(ge=0, le=6)  # 0 = Monday
    start: time
    end: time


class OverrideSchema(BaseModel):
    day: date
    is_available: bool = True
    start: time | None = None
    end: time | None = None


class ScheduleIn(BaseModel):
    name: str = Field(min_length=1, max_length=100)
    timezone: str = Field(min_length=1, max_length=64)
    rules: list[RuleSchema] = Field(default_factory=list)
    overrides: list[OverrideSchema] = Field(default_factory=list)


class ScheduleOut(BaseModel):
    id: uuid.UUID
    name: str
    timezone: str
    rules: list[RuleSchema]
    overrides: list[OverrideSchema]


class CreatedOut(BaseModel):
    id: uuid.UUID


class OrganizationOut(BaseModel):
    id: uuid.UUID
    name: str
    slug: str


class OrganizationIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    slug: str = Field(min_length=3, max_length=100)


class CalendarCredentialsIn(BaseModel):
    server_url: str = Field(min_length=1, max_length=2048)
    username: str = Field(min_length=1, max_length=320)
    password: str = Field(min_length=1, max_length=512)


class CalendarInfoOut(BaseModel):
    name: str
    url: str


class CalendarConnectIn(CalendarCredentialsIn):
    calendar_url: str = Field(min_length=1, max_length=2048)
    calendar_name: str | None = Field(default=None, max_length=255)


class ConnectionOut(BaseModel):
    """One connected external calendar. No credential leaves the server, ever — not even a username
    would be worth hiding, but the password is not here and never will be."""

    id: uuid.UUID
    server_url: str
    username: str
    calendar_name: str | None
    color: str
    # The single calendar bookings are written back to. Exactly one of a user's connections has it.
    mirror_bookings: bool
    mirror_detail: str
    status: str
    last_synced_at: datetime | None


class SyncResultOut(BaseModel):
    synced: int


class MeetingOut(BaseModel):
    id: uuid.UUID
    event_title: str
    # Null for booking-page bookings — the dashboard decrypts the name from ``invitee_private``.
    invitee_name: str | None
    invitee_email: str
    invitee_timezone: str
    start_at: datetime
    end_at: datetime
    status: str
    location: str | None
    meeting_url: str | None
    # Sealed-box blob with the invitee's answers + notes; the host decrypts it in-browser. Null
    # when nothing private was submitted. The server never reads it.
    invitee_private: str | None = None


class BookingQuestionSchema(BaseModel):
    id: str = Field(min_length=1, max_length=64)
    label: str = Field(min_length=1, max_length=200)
    type: Literal["text", "textarea", "phone", "select", "checkbox"] = "text"
    required: bool = False
    options: list[str] = Field(default_factory=list, max_length=50)


class EventTypeIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=2000)
    duration_min: int = Field(gt=0, le=1440)
    slot_interval_min: int = Field(default=15, gt=0, le=1440)
    buffer_before_min: int = Field(default=0, ge=0, le=1440)
    buffer_after_min: int = Field(default=0, ge=0, le=1440)
    min_notice_min: int = Field(default=0, ge=0)
    date_window_days: int = Field(default=60, gt=0, le=365)
    max_per_day: int | None = Field(default=None, gt=0)
    location_type: str = "google_meet"
    active: bool = True
    questions: list[BookingQuestionSchema] = Field(default_factory=list, max_length=30)
    kind: Literal["solo", "round_robin", "collective", "group"] = "solo"
    host_ids: list[uuid.UUID] = Field(default_factory=list, max_length=50)
    capacity: int = Field(default=1, ge=1, le=1000)
    redirect_url: str | None = Field(default=None, max_length=2048)

    _v_redirect = field_validator("redirect_url")(_validate_http_url)


class EventTypeDetailOut(BaseModel):
    id: uuid.UUID
    organization_id: uuid.UUID
    organization_slug: str
    slug: str
    title: str
    description: str | None
    duration_min: int
    slot_interval_min: int
    buffer_before_min: int
    buffer_after_min: int
    min_notice_min: int
    date_window_days: int
    max_per_day: int | None
    location_type: str
    active: bool
    questions: list[BookingQuestionSchema] = Field(default_factory=list)
    kind: str = "solo"
    host_ids: list[uuid.UUID] = Field(default_factory=list)
    capacity: int = 1
    redirect_url: str | None = None


class EventTypeOut(BaseModel):
    id: uuid.UUID
    title: str
    duration_min: int
    location_type: str
    host_name: str
    questions: list[BookingQuestionSchema] = Field(default_factory=list)
    redirect_url: str | None = None
    # The organization's zero-knowledge public key; the booking page seals answers to it. Null
    # only for legacy orgs created before zero-knowledge.
    zk_public_key: str | None = None


class PublicEventTypeOut(BaseModel):
    id: uuid.UUID
    slug: str
    title: str
    description: str | None
    duration_min: int
    location_type: str
    questions: list[BookingQuestionSchema] = Field(default_factory=list)


class BookingPageOut(BaseModel):
    organization_name: str
    event_types: list[PublicEventTypeOut]


class PersonalEventTypeOut(BaseModel):
    """One open booking type on a personal page; booked at /{organization_slug}/{slug}."""

    organization_slug: str
    slug: str
    title: str
    description: str | None
    duration_min: int
    location_type: str


class PersonalPageOut(BaseModel):
    """/u/{handle}: one person's open booking types, in all their organizations."""

    name: str
    event_types: list[PersonalEventTypeOut]


class SlotOut(BaseModel):
    start: datetime
    end: datetime


class AvailabilityOut(BaseModel):
    event_type_id: uuid.UUID
    slots: list[SlotOut]


class BookingIn(BaseModel):
    start_at: datetime
    # No invitee_name: it is zero-knowledge — the booking page seals it into ``invitee_private``
    # and the server never receives it in cleartext.
    invitee_email: EmailStr
    invitee_timezone: str = Field(min_length=1, max_length=64)
    guest_emails: list[EmailStr] = Field(default_factory=list, max_length=10)
    # Sealed-box blob (base64) holding the answers + notes, encrypted in-browser to the org public
    # key. The server stores it as-is and never reads it. Null when nothing private was submitted.
    invitee_private: str | None = Field(default=None, max_length=8192)

    _v_tz = field_validator("invitee_timezone")(_validate_timezone)


class BookingOut(BaseModel):
    id: uuid.UUID
    start_at: datetime
    end_at: datetime
    status: str = "confirmed"


class ManageBookingOut(BaseModel):
    event_title: str
    host_name: str
    organization_slug: str
    event_slug: str
    invitee_name: str | None
    invitee_timezone: str
    duration_min: int
    location_type: str
    start_at: datetime
    end_at: datetime
    status: str


class RescheduleIn(BaseModel):
    start_at: datetime


class MeetingLinkIn(BaseModel):
    """Either a link the host pasted, or a provider GhostCal generates the room for."""

    # Validated (https only) by the use case, which owns the rule; this bound only caps the body.
    url: str | None = Field(default=None, max_length=4096)
    provider: Literal["kmeet"] | None = None

    @model_validator(mode="after")
    def _exactly_one(self) -> MeetingLinkIn:
        if (self.url is None) == (self.provider is None):
            raise ValueError("send either url or provider")
        return self


# --- Calendar (zero-knowledge personal calendar, ADR-0004) ----------------------------------------


class CalendarOut(BaseModel):
    id: uuid.UUID
    name: str
    color: str
    is_default: bool
    is_shared: bool = False
    owner_name: str | None = None
    # Whether the viewer may write to it. Always true for a calendar they own; for a shared one it
    # is what the owner granted.
    can_edit: bool = True
    # The connected CalDAV calendar this one publishes to, if any.
    push_connection_id: uuid.UUID | None = None


class CalendarIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    color: str = Field(default="#00f0ff", max_length=20)

    _v_color = field_validator("color")(_validate_color)


class MirrorDetailIn(BaseModel):
    """What a mirrored booking discloses on the host's external calendar."""

    mirror_detail: Literal["busy", "detailed"]


class CalendarPatchIn(BaseModel):
    """Recolour something that carries a colour but no name of its own (a CalDAV connection)."""

    color: str = Field(max_length=20)

    _v_color = field_validator("color")(_validate_color)


class CalendarUpdateIn(BaseModel):
    """What can be changed on one of your own calendars once it exists: name, colour, or both.

    Both were settable at creation and never afterwards, so the only fix was to delete the calendar
    and lose its events. The name matters most on the default calendar, which the server names
    itself: an English speaker was left with « Mon agenda » for good. An omitted field is left
    alone.
    """

    name: str | None = Field(default=None, min_length=1, max_length=200)
    color: str | None = Field(default=None, max_length=20)

    _v_color = field_validator("color")(_validate_optional_color)

    @field_validator("name")
    @classmethod
    def _strip_name(cls, value: str | None) -> str | None:
        if value is None:
            return None
        value = value.strip()
        if not value:
            raise ValueError("name must not be blank")
        return value

    @model_validator(mode="after")
    def _something_to_change(self) -> CalendarUpdateIn:
        if self.name is None and self.color is None:
            raise ValueError("send name, color or both")
        return self


class EventIn(BaseModel):
    calendar_id: uuid.UUID
    start_at: datetime
    end_at: datetime
    timezone: str = Field(min_length=1, max_length=64)
    all_day: bool = False
    rrule: str | None = Field(default=None, max_length=1024)
    exdates: list[str] = Field(default_factory=list, max_length=512)
    # Sealed {title, description, location} — encrypted in the browser; the server never reads it.
    content: str | None = Field(default=None, max_length=16384)
    reminder_minutes: int | None = Field(default=None, ge=0, le=40320)
    # Up to three reminders. When given, it wins over ``reminder_minutes``; when left out, the
    # reminders after the first are kept as stored (older clients only send the single field).
    reminders_minutes: list[Annotated[int, Field(ge=0, le=40320)]] | None = Field(
        default=None, max_length=3
    )

    _v_tz = field_validator("timezone")(_validate_timezone)
    _v_rrule = field_validator("rrule")(_validate_rrule)
    _v_exdates = field_validator("exdates")(_validate_iso_datetimes)


class EventOut(BaseModel):
    id: uuid.UUID
    calendar_id: uuid.UUID
    start_at: datetime
    end_at: datetime
    timezone: str
    all_day: bool
    rrule: str | None
    exdates: list[str]
    content: str | None
    reminder_minutes: int | None
    reminders_minutes: list[int] = Field(default_factory=list)


class AgendaItemOut(BaseModel):
    source: str
    start: datetime
    end: datetime
    all_day: bool = False
    calendar_id: uuid.UUID | None = None
    event_id: uuid.UUID | None = None
    content: str | None = None
    title: str | None = None
    read_only: bool = False
    reminder_minutes: int | None = None
    reminders_minutes: list[int] = Field(default_factory=list)
    # Qui a réservé, pour les lignes `booking`. `invitee_private` est un sceau que le
    # serveur transporte sans pouvoir le lire ; l'hôte l'ouvre chez lui. Champ distinct de
    # `content`, qui porte l'enveloppe d'un **événement** et n'a pas la même forme :
    # les confondre ferait échouer le déchiffrement sans dire pourquoi.
    invitee_name: str | None = None
    invitee_private: str | None = None
    location: str | None = None
    description: str | None = None


class LinkCreateIn(BaseModel):
    """The browser generated the link's keypair and sends only the PUBLIC half (ADR-0009).

    The private key is not in this request, and never will be: it goes into the URL fragment, which
    browsers do not transmit.
    """

    public_key: str = Field(min_length=1, max_length=2048)
    name: str = Field(default="", max_length=200)


class LinkCreatedOut(BaseModel):
    id: uuid.UUID
    # Shown once. Only its hash is stored, so it cannot be handed out again.
    token: str


class LinkOut(BaseModel):
    id: uuid.UUID
    name: str
    public_key: str
    created_at: datetime
    # Events with no sealed copy for this link yet — what the owner's browser has left to do. A link
    # whose copies are not made shows an empty calendar, which looks like a bug and is not one.
    pending: int


class PendingSealOut(BaseModel):
    event_id: uuid.UUID
    # Sealed to the ORG key. The owner's browser opens it with that, then re-seals to the link key.
    content_sealed: str | None


class SealedCopyIn(BaseModel):
    event_id: uuid.UUID
    # Sealed to the LINK's public key. Ciphertext the server cannot open, next to ciphertext the
    # server already could not open.
    content_sealed: str = Field(min_length=1, max_length=65536)


class SealCopiesIn(BaseModel):
    copies: list[SealedCopyIn] = Field(min_length=1, max_length=200)


class BusyLinkCreateIn(BaseModel):
    name: str = Field(default="", max_length=200)


class BusyLinkCreatedOut(BaseModel):
    id: uuid.UUID
    # Shown once. Only its hash is stored, so it cannot be handed out again.
    token: str


class BusyLinkOut(BaseModel):
    id: uuid.UUID
    name: str
    created_at: datetime


class BusyBlockOut(BaseModel):
    """A stretch of occupied time. There is no title here, and there is no field for one."""

    start_at: datetime
    end_at: datetime


class PublicBusyOut(BaseModel):
    owner_name: str
    owner_timezone: str
    busy: list[BusyBlockOut]


class PublicEventOut(BaseModel):
    start_at: datetime
    end_at: datetime
    all_day: bool
    timezone: str
    rrule: str | None
    exdates: list[str]
    # Opens with the key from the URL fragment, and with nothing else on this server.
    content_sealed: str


class PublicCalendarOut(BaseModel):
    calendar_name: str
    owner_name: str
    events: list[PublicEventOut]


class PublishIn(BaseModel):
    """Publish a calendar to one of your connected CalDAV calendars, or to nowhere."""

    connection_id: uuid.UUID | None = None


class PendingPushOut(BaseModel):
    """One thing waiting to be published. ``content_sealed`` is ciphertext — the browser opens it,
    because nothing on the server can."""

    id: uuid.UUID
    op: Literal["upsert", "delete"]
    external_uid: str
    content_sealed: str | None = None
    start_at: datetime | None = None
    end_at: datetime | None = None
    all_day: bool = False
    rrule: str | None = None


class PushItemIn(BaseModel):
    """An event the browser has opened, on its way to somebody else's CalDAV server.

    This is the only cleartext the server ever sees of a personal event, and it sees it for exactly
    as long as the CalDAV request takes. Nothing here is stored.
    """

    id: uuid.UUID
    op: Literal["upsert", "delete"]
    external_uid: str = Field(min_length=1, max_length=512)
    summary: str = Field(default="", max_length=1000)
    description: str = Field(default="", max_length=8000)
    location: str = Field(default="", max_length=1000)
    start_at: datetime | None = None
    end_at: datetime | None = None
    rrule: str | None = Field(default=None, max_length=1000)

    _v_rrule = field_validator("rrule")(_validate_rrule)


class PushIn(BaseModel):
    items: list[PushItemIn] = Field(min_length=1, max_length=100)


class PushResultOut(BaseModel):
    pushed: int
    # Left in the queue: a stale password or an unreachable server is a reason to try again, not a
    # reason to forget the change.
    failed: int


class ShareIn(BaseModel):
    user_id: uuid.UUID
    # Read-write share. Zero-knowledge holds either way: both are org members and already hold the
    # org key, so an editor unseals and re-seals exactly as the owner does.
    can_edit: bool = False


class ShareOut(BaseModel):
    user_id: uuid.UUID
    name: str
    can_edit: bool = False


class TaskIn(BaseModel):
    # Sealed {title, notes} blob (base64), or null. Due date is cleartext (server sorts/reminds).
    content: str | None = Field(default=None, max_length=16384)
    due_at: datetime | None = None
    # Minutes before due_at to email a content-less reminder; null = none.
    reminder_minutes: int | None = Field(default=None, ge=0, le=40320)  # up to 28 days


class TaskOut(BaseModel):
    id: uuid.UUID
    content: str | None = None
    due_at: datetime | None = None
    completed: bool
    completed_at: datetime | None = None
    created_at: datetime
    reminder_minutes: int | None = None


class TaskCompleteIn(BaseModel):
    completed: bool


# --- Event attendees (personal-calendar invitations) -----------------------------------------


class AttendeeIn(BaseModel):
    email: EmailStr
    name: str | None = Field(default=None, max_length=200)


class AttendeeOut(BaseModel):
    id: uuid.UUID
    email: str
    name: str | None = None
    status: str


class AttendeeAddedOut(BaseModel):
    id: uuid.UUID
    email: str
    # Plaintext RSVP token, returned once so the caller's browser can send the invitation link.
    token: str


class SendInvitationIn(BaseModel):
    # Cleartext supplied by the organiser's browser to build the ICS email; never persisted.
    email: EmailStr
    token: str = Field(min_length=1)
    title: str = Field(min_length=1, max_length=500)
    location: str = Field(default="", max_length=500)
    organizer_name: str = Field(min_length=1, max_length=200)
    start_at: datetime
    end_at: datetime
    all_day: bool = False


class EventInvitePreviewOut(BaseModel):
    start_at: datetime
    end_at: datetime
    timezone: str
    all_day: bool
    status: str


class EventInviteRespondIn(BaseModel):
    status: Literal["accepted", "declined", "tentative"]


# --- Public calendar subscriptions (ICS) -----------------------------------------------------


class SubscriptionIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    url: str = Field(min_length=1, max_length=2048)
    color: str = Field(default="#00d68f", max_length=20)
    _v_color = field_validator("color")(_validate_color)
    # Par défaut faux : un abonnement est informatif tant que son propriétaire
    # n'en décide pas autrement. Voir §`CalendarSubscription.blocks_availability`.
    blocks_availability: bool = False

    _v_url = field_validator("url")(_validate_feed_url)


class SubscriptionPatchIn(BaseModel):
    """Both fields optional, and at least one required.

    `blocks_availability` was mandatory when it was the only thing this route could change. Keeping
    it so would have forced a caller that only wants to recolour a feed to restate a setting it may
    not have read — and restating a boolean you did not intend to touch is how settings get flipped
    by accident.
    """

    blocks_availability: bool | None = None
    color: str | None = Field(default=None, max_length=20)

    _v_color = field_validator("color")(_validate_optional_color)

    @model_validator(mode="after")
    def _at_least_one(self) -> SubscriptionPatchIn:
        if self.blocks_availability is None and self.color is None:
            raise ValueError("nothing to change")
        return self


class SubscriptionOut(BaseModel):
    id: uuid.UUID
    name: str
    url: str
    color: str
    blocks_availability: bool
    status: str
    last_error: str | None = None
    last_synced_at: datetime | None = None


class WeatherDayOut(BaseModel):
    day: date
    weather_code: int
    temp_max: float
    temp_min: float
    precipitation_probability: int | None = None


class PlaceOut(BaseModel):
    name: str
    country: str | None = None
    latitude: float
    longitude: float
