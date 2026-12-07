"""GHOSTCAL_BOOTSTRAP_TOKEN: configuration and the sign-up gate, without a database.

The gate runs against an in-memory repository here, so every combination is cheap to state. What
only PostgreSQL can show (counting accounts under FORCE RLS, the advisory lock, the HTTP route)
is in tests/integration/test_bootstrap.py.
"""

from __future__ import annotations

from datetime import datetime
from typing import Any

import pytest
from pydantic import ValidationError

from ghostcal.application.administration import (
    REGISTRATION_KEY,
    AdministrationRepository,
    StoredRegistrationGate,
    resolve_registration,
)
from ghostcal.application.auth import (
    BootstrapEmailRefused,
    BootstrapRequired,
    RegistrationClosed,
)
from ghostcal.config import Settings

TOKEN = "t" * 40
OWNER = "owner@client.example"


def _settings(**overrides: Any) -> Settings:
    base: dict[str, Any] = {
        "database_url": "postgresql+asyncpg://u:p@localhost:5432/db",
        "redis_url": "redis://localhost:6379/0",
        "secret_key": "s" * 40,
        "token_encryption_key": "k" * 40,
    }
    base.update(overrides)
    return Settings(_env_file=None, **base)  # type: ignore[call-arg]


# --------------------------------------------------------------------------------------------
# Configuration
# --------------------------------------------------------------------------------------------


@pytest.mark.parametrize("value", [None, "", "   "])
def test_unset_or_blank_means_no_bootstrap(value: str | None) -> None:
    assert _settings(bootstrap_token=value).bootstrap_secret is None


def test_a_short_token_stops_the_server_without_repeating_it() -> None:
    short = "only-thirty-one-characters-long"
    assert len(short) == 31
    with pytest.raises(ValidationError) as excinfo:
        _settings(bootstrap_token=short)
    assert "at least 32" in str(excinfo.value)
    assert short not in str(excinfo.value)


def test_a_long_enough_token_is_kept_and_trimmed() -> None:
    assert _settings(bootstrap_token=f"  {TOKEN}\n").bootstrap_secret == TOKEN


def test_the_token_does_not_show_in_the_settings_repr() -> None:
    assert TOKEN not in repr(_settings(bootstrap_token=TOKEN))


# --------------------------------------------------------------------------------------------
# The gate
# --------------------------------------------------------------------------------------------


class FakeRepo(AdministrationRepository):
    def __init__(self, *, accounts: bool = False, stored: str | None = None) -> None:
        self.accounts = accounts
        self.settings: dict[str, str] = {} if stored is None else {REGISTRATION_KEY: stored}
        self.locks = 0

    async def has_accounts(self) -> bool:
        return self.accounts

    async def lock_bootstrap(self) -> None:
        self.locks += 1

    async def get_setting(self, key: str) -> str | None:
        return self.settings.get(key)

    async def set_setting(self, key: str, value: str, now: datetime) -> None:
        self.settings[key] = value


def _gate(
    repo: FakeRepo,
    *,
    token: str | None = TOKEN,
    fixed: str | None = None,
    admins: tuple[str, ...] = (OWNER,),
) -> StoredRegistrationGate:
    return StoredRegistrationGate(
        repo,
        fixed,  # type: ignore[arg-type]
        bootstrap_token=token,
        admin_emails=admins,
    )


async def test_without_a_token_nothing_changes() -> None:
    repo = FakeRepo(accounts=False)
    gate = _gate(repo, token=None)
    assert await gate.is_open() is True
    await gate.admit(email="anyone@example.test", bootstrap_token=None)
    # No token configured: no lock either, the sign-up path costs what it always cost.
    assert repo.locks == 0


@pytest.mark.parametrize("presented", [None, "", "wrong", TOKEN[:-1], TOKEN + "x"])
async def test_the_first_account_needs_the_exact_token(presented: str | None) -> None:
    repo = FakeRepo(accounts=False)
    with pytest.raises(BootstrapRequired):
        await _gate(repo).admit(email=OWNER, bootstrap_token=presented)
    assert repo.locks == 1


async def test_the_first_account_with_the_token_and_an_admin_address() -> None:
    repo = FakeRepo(accounts=False)
    await _gate(repo).admit(email=" Owner@Client.Example ", bootstrap_token=TOKEN)


async def test_the_token_is_not_enough_for_another_address() -> None:
    with pytest.raises(BootstrapEmailRefused):
        await _gate(FakeRepo(accounts=False)).admit(
            email="someone-else@example.test", bootstrap_token=TOKEN
        )


async def test_without_an_admin_list_the_token_alone_decides() -> None:
    await _gate(FakeRepo(accounts=False), admins=()).admit(
        email="whoever@example.test", bootstrap_token=TOKEN
    )


@pytest.mark.parametrize("fixed", ["open", "closed", None])
async def test_while_bootstrapping_the_switch_is_not_consulted(fixed: str | None) -> None:
    gate = _gate(FakeRepo(accounts=False, stored="open"), fixed=fixed)
    # Reported closed to every client...
    assert await gate.is_open() is False
    # ...pinned open or not, a sign-up without the token is refused...
    with pytest.raises(BootstrapRequired):
        await gate.admit(email=OWNER, bootstrap_token=None)
    # ...and pinned closed or not, the token holder gets in.
    await gate.admit(email=OWNER, bootstrap_token=TOKEN)


async def test_once_an_account_exists_the_token_is_ignored_and_signup_is_closed() -> None:
    gate = _gate(FakeRepo(accounts=True))
    assert await gate.is_open() is False
    for presented in (None, TOKEN):
        with pytest.raises(RegistrationClosed):
            await gate.admit(email=OWNER, bootstrap_token=presented)


async def test_after_bootstrap_the_view_can_open_signup() -> None:
    gate = _gate(FakeRepo(accounts=True, stored="open"))
    assert await gate.is_open() is True
    await gate.admit(email="new@example.test", bootstrap_token=None)


async def test_after_bootstrap_the_environment_still_wins() -> None:
    gate = _gate(FakeRepo(accounts=True), fixed="open")
    assert await gate.is_open() is True
    await gate.admit(email="new@example.test", bootstrap_token=None)


def test_the_default_is_open_without_a_token_and_closed_with_one() -> None:
    assert resolve_registration(None, None).open is True
    assert resolve_registration(None, None, default_open=False).open is False
    # A choice made, from the view or the environment, is never overridden by the default.
    assert resolve_registration(None, "open", default_open=False).open is True
    assert resolve_registration("open", None, default_open=False).open is True
