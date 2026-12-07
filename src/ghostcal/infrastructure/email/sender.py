"""Transactional email via Brevo, Resend or an SMTP relay, with a logging fallback when none is
configured."""

from __future__ import annotations

import asyncio
import base64
import logging
import smtplib
import ssl
from collections.abc import Sequence
from email.message import EmailMessage
from email.utils import formatdate, make_msgid, parseaddr

import httpx

from ghostcal.application.ports.email import Attachment, EmailSender
from ghostcal.config import Settings

logger = logging.getLogger("ghostcal.email")

_RESEND_ENDPOINT = "https://api.resend.com/emails"
_BREVO_ENDPOINT = "https://api.brevo.com/v3/smtp/email"


class ResendEmailSender:
    def __init__(self, api_key: str, sender: str) -> None:
        self._api_key = api_key
        self._sender = sender

    async def send(
        self,
        *,
        to: str,
        subject: str,
        html: str,
        attachments: Sequence[Attachment] | None = None,
    ) -> None:
        payload: dict[str, object] = {
            "from": self._sender,
            "to": [to],
            "subject": subject,
            "html": html,
        }
        if attachments:
            payload["attachments"] = [
                {
                    "filename": a.filename,
                    "content": base64.b64encode(a.content).decode("ascii"),
                    "content_type": a.content_type,
                }
                for a in attachments
            ]
        async with httpx.AsyncClient(timeout=10.0) as client:
            response = await client.post(
                _RESEND_ENDPOINT,
                headers={"Authorization": f"Bearer {self._api_key}"},
                json=payload,
            )
            response.raise_for_status()


class BrevoEmailSender:
    """Transactional email through Brevo's HTTP API.

    Deliberately the API and not Brevo's SMTP relay. The relay is one more set of
    credentials to carry, and a self-serve product is deployed on customer machines
    whose egress address nobody knows in advance — an SMTP relay that authorises by
    IP cannot follow it. One key posted from anywhere can.
    """

    def __init__(self, api_key: str, sender: str) -> None:
        self._api_key = api_key
        # Brevo wants the sender split into a structured object, where Resend takes the
        # RFC 5322 string as-is. Passing `GhostCal <noreply@…>` through unsplit is
        # rejected, so the same `email_from` setting has to be parsed for this provider.
        name, address = parseaddr(sender)
        self._sender: dict[str, str] = {"email": address or sender}
        if name:
            self._sender["name"] = name

    async def send(
        self,
        *,
        to: str,
        subject: str,
        html: str,
        attachments: Sequence[Attachment] | None = None,
    ) -> None:
        payload: dict[str, object] = {
            "sender": self._sender,
            "to": [{"email": to}],
            "subject": subject,
            "htmlContent": html,
        }
        if attachments:
            # `attachment`, singular, and the field is `name` rather than `filename` —
            # Brevo's shape, not Resend's. It also carries no content type: the provider
            # derives it from the extension.
            payload["attachment"] = [
                {
                    "name": a.filename,
                    "content": base64.b64encode(a.content).decode("ascii"),
                }
                for a in attachments
            ]
        async with httpx.AsyncClient(timeout=10.0) as client:
            response = await client.post(
                _BREVO_ENDPOINT,
                headers={"api-key": self._api_key},
                json=payload,
            )
            response.raise_for_status()


class SmtpEmailSender:
    """Transactional email through an SMTP relay (Brevo's `smtp-relay.brevo.com:587` for hosted
    instances, ADR 0016).

    Always encrypted, and verified: STARTTLS on the submission port, or implicit TLS, with the
    system's certificate store. A relay that does not offer STARTTLS is refused rather than spoken
    to in clear, since the next thing said would be the password.

    `smtplib` blocks, so the exchange runs in a thread: the sender is awaited from the event loop
    of the API and of the Celery tasks alike.
    """

    def __init__(
        self,
        *,
        host: str,
        port: int,
        security: str,
        username: str,
        password: str,
        sender: str,
        timeout: float = 10.0,
    ) -> None:
        self._host = host
        self._port = port
        self._security = security
        self._username = username
        self._password = password
        self._sender = sender
        self._timeout = timeout

    async def send(
        self,
        *,
        to: str,
        subject: str,
        html: str,
        attachments: Sequence[Attachment] | None = None,
    ) -> None:
        message = EmailMessage()
        message["From"] = self._sender
        message["To"] = to
        message["Subject"] = subject
        message["Date"] = formatdate(localtime=False)
        _, address = parseaddr(self._sender)
        domain = address.rpartition("@")[2] or None
        message["Message-ID"] = make_msgid(domain=domain)
        message.set_content(html, subtype="html")
        for a in attachments or ():
            maintype, _, subtype = a.content_type.partition("/")
            message.add_attachment(
                a.content,
                maintype=maintype or "application",
                subtype=subtype or "octet-stream",
                filename=a.filename,
            )
        await asyncio.to_thread(self._deliver, message)

    def _deliver(self, message: EmailMessage) -> None:
        context = ssl.create_default_context()
        smtp: smtplib.SMTP
        if self._security == "tls":
            smtp = smtplib.SMTP_SSL(self._host, self._port, timeout=self._timeout, context=context)
        else:
            smtp = smtplib.SMTP(self._host, self._port, timeout=self._timeout)
        with smtp:
            if self._security != "tls":
                smtp.ehlo()
                if not smtp.has_extn("starttls"):
                    raise smtplib.SMTPNotSupportedError(
                        f"{self._host} does not offer STARTTLS: refusing to send in clear"
                    )
                smtp.starttls(context=context)
                smtp.ehlo()
            if self._username:
                smtp.login(self._username, self._password)
            smtp.send_message(message)


class LogEmailSender:
    """Dev fallback: log the message instead of sending it (no provider configured)."""

    async def send(
        self,
        *,
        to: str,
        subject: str,
        html: str,
        attachments: Sequence[Attachment] | None = None,
    ) -> None:
        names = ", ".join(a.filename for a in attachments) if attachments else "none"
        logger.warning(
            "Email NOT sent (no provider key). to=%s subject=%s attachments=[%s]\n%s",
            to,
            subject,
            names,
            html,
        )


def build_email_sender(settings: Settings) -> EmailSender:
    # Brevo wins when both are set: it is the provider the estate authenticated its
    # sending domain with, so it is the one whose messages survive a DMARC p=reject.
    if settings.brevo_api_key is not None:
        return BrevoEmailSender(settings.brevo_api_key.get_secret_value(), settings.email_from)
    if settings.resend_api_key is not None:
        return ResendEmailSender(settings.resend_api_key.get_secret_value(), settings.email_from)
    # Last of the three: an operator who has set an API key chose that provider on purpose.
    if settings.smtp_enabled:
        return SmtpEmailSender(
            host=settings.smtp_host.strip(),
            port=settings.smtp_port,
            security=settings.smtp_security,
            username=settings.smtp_username.strip(),
            password=(settings.smtp_password.get_secret_value() if settings.smtp_password else ""),
            sender=settings.email_from,
        )
    logger.warning(
        "None of GHOSTCAL_BREVO_API_KEY, GHOSTCAL_RESEND_API_KEY or GHOSTCAL_SMTP_HOST is set "
        "— emails will be logged, not sent."
    )
    return LogEmailSender()
