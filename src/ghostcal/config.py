"""Application configuration — 12-factor, validated, fail-fast at startup.

All configuration comes from the environment (or a local .env in development). Importing
``settings`` triggers validation; a missing or malformed required value raises immediately
rather than failing deep inside a request.
"""

from __future__ import annotations

import ipaddress
from functools import lru_cache
from typing import Literal
from urllib.parse import urlparse

from pydantic import Field, PostgresDsn, RedisDsn, SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        env_prefix="GHOSTCAL_",
        extra="forbid",
    )

    environment: Literal["development", "staging", "production"] = "development"
    log_level: str = "INFO"

    # Browser origins allowed to call the API (the Next.js frontend in dev).
    cors_allow_origins: list[str] = ["http://localhost:3000"]

    # Core infrastructure.
    # database_url: the *application* connection — a NON-superuser, NON-BYPASSRLS role, so
    #   Row-Level Security policies always apply.
    # database_admin_url: a privileged role used only by Alembic migrations and role bootstrap
    #   (owns the schema, creates policies). Never used to serve requests.
    database_url: PostgresDsn
    database_admin_url: PostgresDsn | None = None
    redis_url: RedisDsn

    # Auth / crypto
    secret_key: SecretStr = Field(min_length=32)
    access_token_ttl_seconds: int = 900  # 15 min
    refresh_token_ttl_seconds: int = 60 * 60 * 24 * 30  # 30 days
    email_verification_ttl_seconds: int = 60 * 60 * 24  # 24 h
    # Shorter than the verification link on purpose: this one starts a password reset, so the
    # window in which a stolen mailbox is worth something should be the smaller of the two.
    password_reset_ttl_seconds: int = 60 * 60  # 1 h
    invitation_ttl_seconds: int = 60 * 60 * 24 * 7  # 7 days

    # Encryption key for calendar tokens at rest (envelope key, base64)
    token_encryption_key: SecretStr = Field(min_length=32)

    # Where the frontend lives — used to build links sent by email.
    frontend_base_url: str = "http://localhost:3001"

    # Where the sibling GhostMail lives, if this deployment has one.
    #
    # Served to the browser at runtime rather than compiled in. The "email these
    # guests" button used to read NEXT_PUBLIC_GHOSTMAIL_URL, which Next inlines
    # at BUILD time -- so the published image carried `http://localhost:3002` in
    # its bundle, and setting the variable on the host changed nothing. Measured
    # 2026-08-16: the button opened a dead tab on the user's own machine.
    #
    # None means no GhostMail here, and the frontend hides the button rather
    # than offering a link that goes nowhere. Absent is a real answer for a
    # self-hosted product: most deployments run one app, not the suite.
    ghostmail_url: str | None = None

    # Where "Privacy policy" points on the entry screens.
    #
    # The default serves this deployment's own suite page, which is right when
    # StackOps hosts it. It is wrong for a self-hosted instance: there the data
    # controller is whoever runs it, and pointing at our page would make them
    # publish commitments they never made -- our contact, our processors, our
    # retention windows. A regulatory statement about the wrong company.
    #
    # Same reason as ghostmail_url for living here and not in NEXT_PUBLIC_*: it
    # is a per-deployment fact, and Next writes those into the bundle at build
    # time. One published image, many deployments.
    privacy_url: str = "https://ghostsuite.cloud/confidentialite/"

    # SSO / OIDC (single operator-configured provider). Off by default: when disabled, the OIDC
    # routes 404 and the frontend hides the SSO button. Authentication only — the zero-knowledge
    # content is still unlocked by a separate encryption passphrase (the server never sees it).
    oidc_enabled: bool = False
    oidc_issuer: str | None = None  # e.g. https://accounts.google.com — discovery via .well-known
    oidc_client_id: str | None = None
    oidc_client_secret: SecretStr | None = None
    # The provider redirects here after consent; must exactly match the app's callback URL and be
    # registered with the IdP. Defaults to the API's own callback if unset.
    oidc_redirect_uri: str | None = None
    # Expected ``aud`` on a GhostAuth access token presented by the ghostboard portal. Defaults to
    # the client id — the common case, where GhostAuth mints tokens whose audience is the requesting
    # client. Set this when the realm issues a distinct resource identifier instead.
    oidc_audience: str | None = None
    # Treat the address as vouched for when it comes from `oidc_issuer`, even
    # though the provider never emits `email_verified`.
    #
    # **False by default, and it must stay that way.** The address is what proves
    # who the caller is: it links an SSO login to an existing account, and it is
    # what `accept_organization_invitation` accepts as ownership of an invited
    # address. An address the provider has not vouched for is worth nothing here,
    # and an absent claim counts as unverified — a provider that omits it has not
    # made the assertion.
    #
    # Some providers never make it while still guaranteeing the identity by other
    # means. Cloudflare Access is one: its OIDC discovery advertises no
    # `claims_supported`, yet the identity comes from Google Workspace and its
    # Access policy decides who may even reach the consent screen. Measured on
    # 2026-08-13 — **no first SSO login could succeed, for anyone**, and the
    # refusal was indistinguishable from a deliberate configuration.
    #
    # This flag therefore moves the proof **from the claim to the issuer**. It
    # applies only to identities whose issuer is exactly `oidc_issuer`, never to
    # any other. Turn it on only if the answer is yes to: *does this issuer
    # already refuse addresses it has not verified possession of?*
    oidc_trust_issuer_email: bool = False

    # How often the worker re-syncs each connected CalDAV calendar's busy time.
    caldav_sync_interval_seconds: int = 900  # 15 min
    # How often the worker refreshes subscribed public ICS feeds.
    subscription_sync_interval_seconds: int = 3600  # 1 h

    # Which peers may be believed when they send X-Forwarded-For.
    #
    # The app sits behind the Next same-origin proxy, so the socket peer is the proxy and the real
    # client is in the header. But a header is client-controlled: honouring it from *any* peer lets
    # anyone mint a fresh rate-limit bucket per request, which is what the auth limiter exists to
    # prevent. Only peers inside these ranges are believed; everyone else is rate-limited on the
    # address they actually connected from.
    #
    # Defaults to loopback and the private ranges, which is where a reverse proxy lives in every
    # supported topology. Set it to [] if the app is exposed directly, with no proxy in front.
    trusted_proxy_cidrs: list[str] = [
        "127.0.0.0/8",
        "::1/128",
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "fc00::/7",
    ]

    # Private networks the server may fetch calendars from, e.g. ["192.168.1.0/24"].
    #
    # Empty by default, which is the right posture for a hosted deployment: the SSRF guard refuses
    # every private address. But GhostCal is self-hostable, and a self-hoster's Nextcloud or
    # Radicale lives on their LAN, so under the default they could never connect their own
    # calendar. Naming a range here opens exactly that range and nothing else.
    #
    # It applies to CalDAV connections and ICS subscriptions only — never to webhooks, whose
    # target any org manager can set, and never to the link-local range, so the cloud-metadata
    # address (169.254.169.254) stays unreachable however this is configured.
    calendar_allowed_private_cidrs: list[str] = []

    # Booking reminders: how often the worker scans for due reminders, and the offsets (minutes
    # before the meeting) at which an invitee is reminded. Default: 24 h and 1 h before.
    reminder_scan_interval_seconds: int = 300  # 5 min
    reminder_offsets_minutes: list[int] = [1440, 60]

    # How often the worker purges bookings past their organization's retention window. Daily: the
    # window is measured in days, so scanning more often would only burn cycles — and this is the
    # one periodic job that destroys data.
    retention_purge_interval_seconds: int = 86400  # 24 h

    # Per-IP rate limits (requests/minute) on abuse-prone public endpoints.
    booking_rate_limit_per_minute: int = 20
    vote_rate_limit_per_minute: int = 60
    # Tighter limit on auth endpoints (login/register/etc.): brute-force + Argon2 CPU-DoS guard.
    auth_rate_limit_per_minute: int = 10

    # Database connection pool, per process. The app, the Celery worker and beat each hold their
    # own, so the ceiling is (pool + overflow) x processes — size it against Postgres
    # `max_connections` (100 by default) rather than discovering the limit under load.
    db_pool_size: int = 5
    db_max_overflow: int = 10

    # Hard limits on how long one statement, or one idle transaction, may hold a connection.
    # Without these a single pathological query pins a connection until someone notices, and the
    # first real load event becomes an outage instead of a slowdown. Generous enough that no
    # legitimate query is near them.
    db_statement_timeout_ms: int = 15_000
    db_idle_in_transaction_timeout_ms: int = 30_000

    # How long computed availability is cached (seconds). Short, so freshly-taken slots clear fast.
    availability_cache_ttl_seconds: int = 45

    # Check new passwords against the Have I Been Pwned breach corpus.
    #
    # Uses the k-anonymity range API: five hex characters of the password's SHA-1 leave this
    # server, nothing else — no account identifier, no cookies — and the comparison happens here
    # among the several hundred hashes sharing that prefix. Small, but not nothing, which is why
    # it is a switch: set false for a deployment that must make no third-party calls at all.
    # The check fails open, so an unreachable HIBP never blocks a registration.
    password_breach_check_enabled: bool = True

    # Port the Celery worker serves its Prometheus metrics on. Counters incremented in a worker
    # are invisible to the API's /metrics — a different process, a different registry — so the
    # worker exposes its own. Set 0 to disable.
    metrics_port: int = 9101

    # Celery task limits. Soft raises an exception the task can unwind from; hard kills it.
    # Nothing in this app should legitimately run for minutes.
    task_soft_time_limit_seconds: int = 300  # 5 min
    task_time_limit_seconds: int = 360  # 6 min

    # How many times a network-bound task retries, and the first backoff step (doubling, jittered).
    task_max_retries: int = 3
    task_retry_backoff_seconds: int = 10

    # Transactional email. Brevo is tried first, then Resend; with neither key set the
    # messages are logged instead of sent — which is a fine default for development and a
    # silent outage in production, so `is_production` deployments must set one.
    #
    # Brevo is the provider the sending domain is authenticated with (DKIM + SPF). A domain
    # under DMARC p=reject rejects — not junks — mail that no provider has signed for it, so
    # the choice of provider and the choice of `email_from` are not independent.
    brevo_api_key: SecretStr | None = None
    resend_api_key: SecretStr | None = None
    email_from: str = "GhostCal <onboarding@resend.dev>"

    # An SMTP relay, tried after both API keys (ADR 0016). For hosted instances: an SMTP key can
    # only send mail, where a Brevo API key also reads and edits the whole account, and the key
    # sits on every customer machine. Empty host: no SMTP. The connection is always encrypted:
    # `starttls` (port 587) or `tls` (implicit TLS, port 465); credentials never travel in clear.
    smtp_host: str = ""
    smtp_port: int = Field(default=587, ge=1, le=65535)
    smtp_security: Literal["starttls", "tls"] = "starttls"
    smtp_username: str = ""
    smtp_password: SecretStr | None = None

    # Instance administrators: addresses separated by commas or spaces, compared case-insensitively.
    # Empty, nobody administers the instance and the administration view does not exist. Read at
    # startup, like every setting here: after editing `.env`, `podman compose up -d` again (a
    # plain restart keeps the old environment).
    admin_emails: str = ""

    # Sign-up. `open` or `closed` pins it, and the administration view then shows it without a
    # button. Empty (the default) leaves the choice to the view, stored in `instance_settings`;
    # with no choice made, sign-up stays open, as it always was. Anything else stops the server
    # at startup: guessing a security setting from a typo (`close`, `false`) is worse than not
    # starting.
    registration: str = ""

    # One-time bootstrap token, for an instance deployed by someone other than its owner (a host
    # provisioning it for a customer). While the instance has no account at all, creating one
    # requires this token, whatever the sign-up setting says, and only for an address listed in
    # `admin_emails` when that list is set. Once an account exists it is ignored. Its presence also
    # turns the sign-up default to closed. Empty: none of this, behaviour unchanged.
    #
    # Without it, a freshly deployed instance belongs to whoever reaches it first: the host knows
    # the address before the owner has clicked anything, and so can anyone watching certificate
    # transparency logs, where every new hostname is published within seconds.
    bootstrap_token: SecretStr | None = None

    @property
    def is_production(self) -> bool:
        return self.environment == "production"

    @property
    def instance_admin_emails(self) -> frozenset[str]:
        return frozenset(
            part.strip().lower() for part in self.admin_emails.replace(",", " ").split() if part
        )

    @property
    def registration_fixed(self) -> Literal["open", "closed"] | None:
        value = self.registration.strip().lower()
        if value == "open":
            return "open"
        if value == "closed":
            return "closed"
        return None

    @property
    def bootstrap_secret(self) -> str | None:
        """The bootstrap token, or None when unset or blank (how templates write "absent")."""
        if self.bootstrap_token is None:
            return None
        value = self.bootstrap_token.get_secret_value().strip()
        return value or None

    @model_validator(mode="after")
    def _reject_short_bootstrap_token(self) -> Settings:
        # The token is the only thing standing between a fresh instance and whoever finds it
        # first, so a guessable one is worse than none: it reads as protected while it is not.
        # The message never repeats the value.
        secret = self.bootstrap_secret
        if secret is not None and len(secret) < 32:
            raise ValueError(
                f"bootstrap_token: {len(secret)} characters, at least 32 required "
                "(generate one with `openssl rand -base64 48`), or leave it empty"
            )
        return self

    @field_validator("brevo_api_key", "resend_api_key", "smtp_password", mode="before")
    @classmethod
    def _empty_key_is_no_key(cls, value: object) -> object:
        # `compose.yaml` renders an unset key as `${GHOSTCAL_RESEND_API_KEY:-}`, an empty string.
        # Taken as a key, it picked Resend with no credentials and shadowed the providers after it
        # (the SMTP relay among them): every send then failed with a 401.
        if isinstance(value, str) and not value.strip():
            return None
        return value

    @property
    def smtp_enabled(self) -> bool:
        return bool(self.smtp_host.strip())

    @model_validator(mode="after")
    def _smtp_credentials_go_together(self) -> Settings:
        # A login without its password, or the reverse, is a half-pasted configuration. Sending
        # unauthenticated instead would be refused by the relay at the first message, long after
        # startup, in a worker log nobody reads. The message never repeats the password.
        if not self.smtp_enabled:
            return self
        has_user = bool(self.smtp_username.strip())
        has_password = (
            self.smtp_password is not None and self.smtp_password.get_secret_value() != ""
        )
        if has_user != has_password:
            raise ValueError(
                "smtp_username and smtp_password go together: set both, or neither for a "
                "relay that needs no authentication"
            )
        return self

    @model_validator(mode="after")
    def _reject_unknown_registration(self) -> Settings:
        if self.registration.strip().lower() not in {"", "open", "closed"}:
            raise ValueError(
                f"registration: {self.registration!r} is neither 'open' nor 'closed' "
                "(leave it empty to decide from the administration view)"
            )
        return self

    @model_validator(mode="after")
    def _reject_placeholder_secrets(self) -> Settings:
        # Outside development, refuse the .env.example placeholders so a half-configured deploy
        # can't ship a publicly-known signing/encryption key (JWT forgery / dump decryption).
        if self.environment == "development":
            return self
        for name in ("secret_key", "token_encryption_key"):
            value = getattr(self, name).get_secret_value()
            if "change-me" in value.lower():
                raise ValueError(
                    f"{name} is still a placeholder — set a real secret outside development"
                )
        return self

    @model_validator(mode="after")
    def _reject_development_frontend_url(self) -> Settings:
        # Fail fast, pour la même raison que le CIDR ci-dessous : un déploiement qui garde
        # l'URL de développement **fonctionne**. L'inscription réussit, le courriel part, et
        # il porte un lien vers `localhost:3001` — que seul le destinataire voit échouer, sur
        # sa machine, sans que rien ne remonte côté serveur. La panne est totale et muette.
        #
        # Constaté en production sur cal.ghostsuite.cloud le 25 septembre 2026 : le courriel
        # de vérification menait à `localhost:3001/verify-email?token=…`. Aucun compte ne
        # pouvait être validé, et rien dans les journaux ne le disait.
        #
        # Trois liens sortants sont construits depuis ce réglage, pas un seul — la
        # vérification d'adresse (`application/auth.py`), les invitations d'organisation
        # (`application/organizations.py`) et la gestion des tâches
        # (`infrastructure/tasks.py`). Les trois cassent ensemble.
        if self.environment == "development":
            return self
        hote = urlparse(self.frontend_base_url).hostname or ""
        if hote in {"localhost", "127.0.0.1", "::1", "0.0.0.0"}:
            raise ValueError(
                "frontend_base_url pointe encore sur "
                f"{self.frontend_base_url!r} — hors développement, GHOSTCAL_FRONTEND_BASE_URL "
                "doit porter l'adresse publique du client, sans quoi tout lien envoyé par "
                "courriel mène chez le destinataire et non chez vous"
            )
        return self

    @model_validator(mode="after")
    def _parse_allowed_private_cidrs(self) -> Settings:
        # Fail fast: a typo'd CIDR would otherwise surface as a calendar that silently never
        # connects, which is indistinguishable from the guard doing its job.
        for cidr in self.calendar_allowed_private_cidrs:
            try:
                network = ipaddress.ip_network(cidr, strict=False)
            except ValueError as exc:
                raise ValueError(
                    f"calendar_allowed_private_cidrs: {cidr!r} is not a network"
                ) from exc
            if network.is_link_local:
                raise ValueError(
                    f"calendar_allowed_private_cidrs: {cidr!r} is link-local, which the egress "
                    "guard never opens (it holds the cloud-metadata address)"
                )
        return self

    @model_validator(mode="after")
    def _require_oidc_config_when_enabled(self) -> Settings:
        # Fail fast: enabling OIDC without a full provider config would 500 on first login.
        if self.oidc_enabled and not (
            self.oidc_issuer and self.oidc_client_id and self.oidc_client_secret
        ):
            raise ValueError(
                "oidc_enabled=true requires oidc_issuer, oidc_client_id and oidc_client_secret"
            )
        return self


@lru_cache
def get_settings() -> Settings:
    """Cached singleton. Call sites depend on this, not the module-level instance,
    so tests can override the environment before first access."""
    return Settings()  # values come from the environment
