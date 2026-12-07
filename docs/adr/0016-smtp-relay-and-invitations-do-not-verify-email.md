# ADR-0016: An SMTP relay for hosted instances; an invitation does not verify an address

## Status

Accepted, 2026-12-07. Amends [ADR-0012](0012-brevo-as-the-transactional-email-provider.md) on one
point: SMTP is now a supported way to send.

## Context

A load test on an instance hosted by StackOps (App Manager, one VM per customer) found that invited
team members could never sign in. Sign-in requires a verified address (`EmailNotVerified`), the
address is verified by a link sent by email, and the instance had no mail provider: with neither
`GHOSTCAL_BREVO_API_KEY` nor `GHOSTCAL_RESEND_API_KEY`, messages go to the log. The administrator
got in through the bootstrap link (ADR-0015); nobody after them could.

Two ways out were on the table: give every hosted instance a working mail route, or let the
invitation itself count as proof of the address.

## Decision

### 1. An invitation does not verify the invitee's address

Accepting an invitation proves that the person holds the invitation **token**, not that they
control the invited **mailbox**. The token would only prove the mailbox if the mailbox were the only
place it had travelled through, and it is not:

- `POST /v1/orgs/.../invitations` returns the plaintext token to the inviter's browser, which
  builds the "secure link" (`/invitations/<token>#k=<grant key>`) and shows it to the
  administrator to pass on by any channel. The administrator, and whoever they forward it to,
  hold the same token as the mailbox;
- accepting requires a signed-in account (`POST /v1/invitations/{token}/accept` takes the current
  user), and signing in already requires a verified address. The invitation comes after
  verification, not instead of it.

Marking the address verified on acceptance would therefore let an administrator, or anyone holding
a forwarded link, create a "verified" account for an address they do not own. A verified address
is what links an SSO login to an existing account and what `accept_organization_invitation` treats
as ownership of an invited address, so the shortcut would be an account takeover path, not a
convenience. Rejected.

### 2. SMTP relay, as a third provider

`SmtpEmailSender`, configured by `GHOSTCAL_SMTP_HOST`, `GHOSTCAL_SMTP_PORT` (587),
`GHOSTCAL_SMTP_SECURITY` (`starttls` or `tls`), `GHOSTCAL_SMTP_USERNAME`, `GHOSTCAL_SMTP_PASSWORD`,
with `GHOSTCAL_EMAIL_FROM` as for the other providers. Order: Brevo API, Resend, SMTP, log. An
operator who sets an API key chose that provider on purpose.

ADR-0012 preferred Brevo's HTTP API to its SMTP relay, for a reason that does not hold for the
relay itself: a relay that authorises by source IP cannot follow customer machines, and Brevo's
relay authorises by login and SMTP key, like the API. What decides it for hosted instances is what
a leaked credential can do. The credential sits on every customer VM, in an environment file
readable by the `apps` user:

- a Brevo **API key** reads and changes the whole Brevo account: contacts, campaigns, senders,
  other keys;
- a Brevo **SMTP key** sends mail, and nothing else.

The narrower key is the one to spread across machines we do not fully control. The API stays the
first choice for deployments that already use it.

The connection is always encrypted and the certificate verified: STARTTLS on 587 (a relay that
does not offer it is refused before any credential is sent), or implicit TLS on 465. There is no
plaintext mode; a local test relay can use a TLS-capable catcher.

A login without its password, or the reverse, stops the process at startup instead of failing at
the first message in a worker log.

## Consequences

- Hosted instances get `GHOSTCAL_SMTP_*` from App Manager (its catalog and global settings); the
  SMTP key is a podman secret of App Manager, rendered into the instance's environment file.
- `GHOSTCAL_EMAIL_FROM` must be on a domain the relay's account is authenticated for (DKIM, SPF):
  under DMARC `p=reject`, anything else is refused, as ADR-0012 already notes.
- Without any provider, the log fallback and its warning stay, and invited users still cannot sign
  in. That is deliberate: the fix is a mail route, not a weaker proof of identity.
