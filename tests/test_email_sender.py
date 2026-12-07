"""Which provider ghostcal picks, and the shape it posts to each.

Written after the estate discovered that the deployed image had no SMTP branch at all
while its Ansible role rendered five `GHOSTCAL_SMTP_*` variables and asserted on an SMTP
password. Nothing read them, and a mail route that looks configured is worse than one
that is plainly absent — so the selection logic is now pinned by tests rather than by a
comment.
"""

from __future__ import annotations

import smtplib
from email.message import EmailMessage
from typing import Any, ClassVar

import httpx
import pytest
from pydantic import SecretStr

from ghostcal.application.ports.email import Attachment
from ghostcal.config import Settings
from ghostcal.infrastructure.email import sender as sender_module
from ghostcal.infrastructure.email.sender import (
    BrevoEmailSender,
    LogEmailSender,
    ResendEmailSender,
    SmtpEmailSender,
    build_email_sender,
)


def _settings(**overrides: Any) -> Settings:
    champs: dict[str, Any] = {
        "brevo_api_key": None,
        "resend_api_key": None,
        "email_from": "GhostCal <noreply@stackops.ch>",
        "smtp_host": "",
        "smtp_port": 587,
        "smtp_security": "starttls",
        "smtp_username": "",
        "smtp_password": None,
    }
    champs.update(overrides)
    # `model_construct` skips validation on purpose: this module is about which provider
    # gets picked, not about whether the rest of a full Settings is well-formed.
    return Settings.model_construct(**champs)


def test_no_key_falls_back_to_logging() -> None:
    assert isinstance(build_email_sender(_settings()), LogEmailSender)


def test_resend_is_used_when_it_is_the_only_key() -> None:
    sender = build_email_sender(_settings(resend_api_key=SecretStr("re_x")))
    assert isinstance(sender, ResendEmailSender)


def test_brevo_wins_over_resend() -> None:
    """Brevo is the provider the sending domain is authenticated with.

    Under DMARC p=reject, a message no provider has signed for the domain is rejected
    outright. Preferring the unauthenticated provider would not degrade delivery — it
    would stop it.
    """
    sender = build_email_sender(
        _settings(brevo_api_key=SecretStr("xkeysib_x"), resend_api_key=SecretStr("re_x"))
    )
    assert isinstance(sender, BrevoEmailSender)


def _capture(monkeypatch: pytest.MonkeyPatch, seen: dict[str, Any]) -> None:
    async def handler(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["headers"] = dict(request.headers)
        seen["json"] = __import__("json").loads(request.content)
        return httpx.Response(201, json={"messageId": "1"})

    original = httpx.AsyncClient

    def patched(*args: object, **kwargs: object) -> httpx.AsyncClient:
        kwargs["transport"] = httpx.MockTransport(handler)
        return original(*args, **kwargs)

    monkeypatch.setattr(httpx, "AsyncClient", patched)


async def test_brevo_splits_the_sender_and_uses_its_own_field_names(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Brevo takes a structured sender where Resend takes the RFC 5322 string.

    Passing `GhostCal <noreply@…>` through unsplit is rejected by the API, so the same
    `email_from` setting has to be parsed for this provider and not for the other.
    """
    seen: dict[str, Any] = {}
    _capture(monkeypatch, seen)

    await BrevoEmailSender("xkeysib_x", "GhostCal <noreply@stackops.ch>").send(
        to="invitee@example.org",
        subject="Confirmation",
        html="<p>ok</p>",
        attachments=[Attachment(filename="invite.ics", content=b"BEGIN:VCALENDAR")],
    )

    assert seen["url"] == "https://api.brevo.com/v3/smtp/email"
    assert seen["headers"]["api-key"] == "xkeysib_x"
    assert "authorization" not in seen["headers"]
    assert seen["json"]["sender"] == {"email": "noreply@stackops.ch", "name": "GhostCal"}
    assert seen["json"]["to"] == [{"email": "invitee@example.org"}]
    # `htmlContent`, and `attachment` singular with `name` — Brevo's shape, not Resend's.
    assert seen["json"]["htmlContent"] == "<p>ok</p>"
    assert seen["json"]["attachment"][0]["name"] == "invite.ics"
    assert "html" not in seen["json"]
    assert "attachments" not in seen["json"]


async def test_brevo_accepts_a_bare_address_as_sender(monkeypatch: pytest.MonkeyPatch) -> None:
    """`email_from` is not required to carry a display name."""
    seen: dict[str, Any] = {}
    _capture(monkeypatch, seen)

    await BrevoEmailSender("k", "noreply@stackops.ch").send(
        to="invitee@example.org", subject="s", html="<p>h</p>"
    )

    assert seen["json"]["sender"] == {"email": "noreply@stackops.ch"}


async def test_brevo_raises_on_a_provider_error(monkeypatch: pytest.MonkeyPatch) -> None:
    """A refused send must surface, not be swallowed — the caller retries on it."""

    async def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(401, json={"code": "unauthorized"})

    original = httpx.AsyncClient

    def patched(*args: object, **kwargs: object) -> httpx.AsyncClient:
        kwargs["transport"] = httpx.MockTransport(handler)
        return original(*args, **kwargs)

    monkeypatch.setattr(httpx, "AsyncClient", patched)

    with pytest.raises(httpx.HTTPStatusError):
        await BrevoEmailSender("k", "noreply@stackops.ch").send(
            to="invitee@example.org", subject="s", html="<p>h</p>"
        )


# --- SMTP relay (ADR 0016) ------------------------------------------------------------------


_RELAY = {
    "smtp_host": "smtp-relay.brevo.com",
    "smtp_username": "relay-login@smtp-brevo.com",
    "smtp_password": SecretStr("smtp-key"),
}


def test_smtp_is_used_when_it_is_the_only_provider() -> None:
    assert isinstance(build_email_sender(_settings(**_RELAY)), SmtpEmailSender)


def test_an_empty_smtp_host_means_no_smtp() -> None:
    """A deployment template renders an absent value as an empty string."""
    assert isinstance(build_email_sender(_settings(smtp_host="  ")), LogEmailSender)


def test_api_keys_win_over_smtp() -> None:
    sender = build_email_sender(_settings(brevo_api_key=SecretStr("xkeysib_x"), **_RELAY))
    assert isinstance(sender, BrevoEmailSender)
    sender = build_email_sender(_settings(resend_api_key=SecretStr("re_x"), **_RELAY))
    assert isinstance(sender, ResendEmailSender)


def test_empty_api_keys_do_not_shadow_the_relay() -> None:
    """`compose.yaml` passes an unset key as an empty string; it is no key at all."""
    settings = Settings(
        brevo_api_key="",  # type: ignore[arg-type]
        resend_api_key="  ",  # type: ignore[arg-type]
        smtp_host="smtp-relay.brevo.com",
        smtp_username="relay-login",
        smtp_password="smtp-key",  # type: ignore[arg-type]
    )
    assert settings.brevo_api_key is None
    assert settings.resend_api_key is None
    assert isinstance(build_email_sender(settings), SmtpEmailSender)


def test_smtp_login_without_password_is_refused_at_startup() -> None:
    with pytest.raises(ValueError, match="go together"):
        Settings(smtp_host="smtp-relay.brevo.com", smtp_username="relay-login")
    with pytest.raises(ValueError, match="go together"):
        Settings(smtp_host="smtp-relay.brevo.com", smtp_password=SecretStr("k"))


class _FakeSmtp:
    """Records the SMTP conversation instead of having it."""

    instances: ClassVar[list[_FakeSmtp]] = []

    def __init__(self, host: str, port: int, **kwargs: object) -> None:
        self.host, self.port, self.kwargs = host, port, kwargs
        self.calls: list[str] = []
        self.sent: list[EmailMessage] = []
        self.offers_starttls = True
        _FakeSmtp.instances.append(self)

    def __enter__(self) -> _FakeSmtp:
        return self

    def __exit__(self, *exc: object) -> None:
        self.calls.append("quit")

    def ehlo(self) -> None:
        self.calls.append("ehlo")

    def has_extn(self, name: str) -> bool:
        return name == "starttls" and self.offers_starttls

    def starttls(self, **kwargs: object) -> None:
        self.calls.append("starttls")

    def login(self, user: str, password: str) -> None:
        self.calls.append(f"login:{user}:{password}")

    def send_message(self, message: EmailMessage) -> None:
        self.calls.append("send")
        self.sent.append(message)


@pytest.fixture
def fake_smtp(monkeypatch: pytest.MonkeyPatch) -> type[_FakeSmtp]:
    _FakeSmtp.instances = []
    monkeypatch.setattr(sender_module.smtplib, "SMTP", _FakeSmtp)
    monkeypatch.setattr(sender_module.smtplib, "SMTP_SSL", _FakeSmtp)
    return _FakeSmtp


def _smtp(**overrides: Any) -> SmtpEmailSender:
    fields: dict[str, Any] = {
        "host": "smtp-relay.brevo.com",
        "port": 587,
        "security": "starttls",
        "username": "relay-login@smtp-brevo.com",
        "password": "smtp-key",
        "sender": "GhostCal <noreply@stackops.fr>",
    }
    fields.update(overrides)
    return SmtpEmailSender(**fields)


async def test_smtp_encrypts_before_it_authenticates(fake_smtp: type[_FakeSmtp]) -> None:
    """The password is the next thing said after EHLO: it must not be said in clear."""
    await _smtp().send(to="invitee@example.org", subject="Confirmation", html="<p>ok</p>")

    (conn,) = fake_smtp.instances
    assert (conn.host, conn.port) == ("smtp-relay.brevo.com", 587)
    assert conn.calls == [
        "ehlo",
        "starttls",
        "ehlo",
        "login:relay-login@smtp-brevo.com:smtp-key",
        "send",
        "quit",
    ]


async def test_smtp_refuses_a_relay_without_starttls(
    fake_smtp: type[_FakeSmtp], monkeypatch: pytest.MonkeyPatch
) -> None:
    original = _FakeSmtp.__init__

    def without_tls(self: _FakeSmtp, host: str, port: int, **kwargs: object) -> None:
        original(self, host, port, **kwargs)
        self.offers_starttls = False

    monkeypatch.setattr(_FakeSmtp, "__init__", without_tls)
    with pytest.raises(smtplib.SMTPNotSupportedError):
        await _smtp().send(to="invitee@example.org", subject="s", html="<p>h</p>")
    (conn,) = fake_smtp.instances
    assert not any(c.startswith("login") for c in conn.calls)
    assert "send" not in conn.calls


async def test_smtp_implicit_tls_skips_starttls(fake_smtp: type[_FakeSmtp]) -> None:
    await _smtp(port=465, security="tls").send(to="a@example.org", subject="s", html="<p>h</p>")
    (conn,) = fake_smtp.instances
    assert "starttls" not in conn.calls
    assert conn.calls[0].startswith("login")
    assert "context" in conn.kwargs


async def test_smtp_message_carries_sender_html_and_attachment(
    fake_smtp: type[_FakeSmtp],
) -> None:
    await _smtp().send(
        to="invitee@example.org",
        subject="Confirmation",
        html="<p>ok</p>",
        attachments=[
            Attachment(
                filename="invite.ics", content=b"BEGIN:VCALENDAR", content_type="text/calendar"
            )
        ],
    )
    (message,) = fake_smtp.instances[0].sent
    assert message["From"] == "GhostCal <noreply@stackops.fr>"
    assert message["To"] == "invitee@example.org"
    assert message["Subject"] == "Confirmation"
    assert message["Message-ID"].endswith("@stackops.fr>")
    body = message.get_body(preferencelist=("html",))
    assert body is not None
    assert "<p>ok</p>" in body.get_content()
    (attachment,) = list(message.iter_attachments())
    assert attachment.get_filename() == "invite.ics"
    assert attachment.get_content_type() == "text/calendar"
    assert attachment.get_payload(decode=True) == b"BEGIN:VCALENDAR"


async def test_smtp_without_credentials_does_not_log_in(fake_smtp: type[_FakeSmtp]) -> None:
    await _smtp(username="", password="").send(to="a@example.org", subject="s", html="<p>h</p>")
    assert not any(c.startswith("login") for c in fake_smtp.instances[0].calls)
