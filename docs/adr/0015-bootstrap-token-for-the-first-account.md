# ADR-0015: Bootstrap token for the first account

## Status

Accepted, 2026-12-07.

## Context

StackOps is starting to host GhostCal for customers: a customer subscribes, an instance is
provisioned for them automatically, and they receive its address. Until now an instance was set up
by the person who would use it, and "the first account created is yours" was a safe rule.

It stops being safe when someone else deploys the instance:

- between the deployment and the customer's first visit, the instance is reachable and its sign-up
  is open (open until someone closes it, the default since v0.1.0);
- its hostname is public as soon as the certificate is issued: certificate transparency logs
  publish every new name within seconds, and they are watched;
- whoever signs up first, with an address in `GHOSTCAL_ADMIN_EMAILS` or not, owns an account on
  someone else's instance. With the right address, they administer it.

The host cannot create the account on the customer's behalf either. The account's password wraps
the organization's private key in the browser (ADR-0002): a password chosen by the host would give
the host the key to content it must never be able to read.

## Decision

`GHOSTCAL_BOOTSTRAP_TOKEN`, a one-time token the host generates per instance and sends the
customer inside a link, `https://<instance>/#bootstrap=<token>` (since v0.2.1; see "The token
travels in the fragment" below).

- **Empty or absent: nothing changes.** Every existing instance keeps its behaviour.
- **Shorter than 32 characters: the server refuses to start.** A guessable token reads as
  protection while it is none; the message gives the length, never the value.
- **While the instance has no account**, creating one requires the token (constant-time
  comparison), whatever the open/closed setting says, pinned or stored. When
  `GHOSTCAL_ADMIN_EMAILS` is set, the address must be one of them: the first account is the
  administrator, and a forwarded link must not make someone else the administrator. First SSO
  sign-in, which carries no token, cannot create it. The public `/v1/auth/registration` answers
  closed meanwhile, so the mobile apps, which only know open and closed, hide their sign-up link.
- **Once an account exists, the token is ignored** for good, and the sign-up default (nothing in
  the environment, nothing chosen in the view) becomes **closed** instead of open. The owner opens
  it from the administration view if they want to.
- Refusals carry their own codes, `bootstrap_required` and `bootstrap_email`, so the web app can
  tell the owner what to do. Neither repeats what was sent.
- The web app reads the token from the link and removes it from the address bar at once (history,
  bookmarks, screenshots, `Referer`); it then lives in the page's memory only.

### The token travels in the fragment (v0.2.1)

v0.2.0 sent the owner `https://<instance>/register?bootstrap=<token>`. A query parameter is part of
the request: it reaches the server and is written to the reverse proxy's access log (Caddy logs the
full URI), and to any proxy on the way, before the web app has had a chance to remove it.

Since v0.2.1 the link is `https://<instance>/#bootstrap=<token>`, as in GhostPass. A browser never
sends the fragment to the server, so the token appears in no access log. The web app reads it on `/`
and on `/register`:

- on `/`, it removes the token from the address, keeps it in the page's memory and moves to
  `/register` (a client-side navigation, so the memory survives it); without a token, `/` still
  leads to `/login`. That redirect now happens in the browser, because the server cannot see the
  fragment;
- on `/register`, it reads `#bootstrap=` first, then `?bootstrap=`, and removes whichever it found.

`?bootstrap=` keeps working, for links already sent, but it is the form to avoid. A token that has
already been written to an access log should be treated as exposed: replace it before the owner
uses the link, if the instance still has no account.

### Counting accounts under FORCE RLS

The sign-up transaction runs as the application role, which sees no `users` row it is not bound
to: a plain count answers "empty" on every instance, and bootstrap would never end. The count goes
through the instance-administration policies (migration b8e3f1a6c2d4), opened for that one
statement and closed again before the transaction continues, so a sign-up never runs with every
account visible.

### Two sign-ups at once

Both would see an empty instance and both become "the first". The check and the creation run under
a transaction-scoped advisory lock (`hashtextextended('ghostcal:bootstrap', 0)`), taken only when a
token is configured: the second sign-up waits for the first to commit, then sees its account.

## Consequences

- A host deploys with the token and the owner's address, and sends one link. Nothing has to be
  closed by hand afterwards.
- A self-hoster who sets nothing sees no difference.
- A reload of the sign-up page after the token was removed from the address loses it: the owner
  clicks the link again. Accepted: the alternative was keeping it in storage that outlives the page.
- The token stays in the instance's environment after use. It no longer opens anything, but the
  host may remove it at the next redeployment.

## Alternatives considered

- **The host creates the account and sends a password.** Ruled out by ADR-0002: the password
  wraps the private key.
- **Closed sign-up and an invitation sent by the host.** Needs an account to invite from, which is
  the problem being solved.
- **Restrict the first account to `GHOSTCAL_ADMIN_EMAILS` without a token.** Anyone who knows or
  guesses the owner's address could still take the account, and email verification does not stop
  that: the account exists, with its password, before anyone verifies anything.
