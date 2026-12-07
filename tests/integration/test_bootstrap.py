"""GHOSTCAL_BOOTSTRAP_TOKEN through the HTTP API, against PostgreSQL under FORCE RLS.

An empty instance cannot be had here: the test database is shared by the whole suite and holds
other tests' accounts. So the "no account yet" answer is forced where it is computed,
`SqlAdministrationRepository.has_accounts`, which still runs its real statement first (the RLS
binding it opens and closes stays exercised inside the sign-up transaction). What that statement
answers on its own is tested separately, below, and so is the lock that serialises the first
sign-up.
"""

from __future__ import annotations

import uuid
from collections.abc import AsyncIterator

import pytest
import pytest_asyncio
from httpx import ASGITransport, AsyncClient, Response
from pydantic import SecretStr
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncEngine, async_sessionmaker

from ghostcal.application.administration import StoredRegistrationGate
from ghostcal.application.auth import RegistrationClosed
from ghostcal.application.passwords import NoBreachCheck
from ghostcal.config import get_settings
from ghostcal.infrastructure import ratelimit
from ghostcal.infrastructure.db.administration_repository import SqlAdministrationRepository
from ghostcal.infrastructure.db.session import db_session
from ghostcal.presentation import auth_routes
from ghostcal.presentation.api import app
from tests.integration.conftest import ZK_PLACEHOLDER
from tests.integration.test_oidc import _ISSUER
from tests.integration.test_oidc import _service as _oidc_service

pytestmark = pytest.mark.integration

TOKEN = "bootstrap-" + "x" * 40
PASSWORD = "correct-horse-battery-staple-42"
ZK = {
    "public_key": ZK_PLACEHOLDER.public_key,
    "wrapped_private_key": ZK_PLACEHOLDER.wrapped_private_key,
    "wrap_salt": ZK_PLACEHOLDER.wrap_salt,
    "recovery_wrapped_private_key": ZK_PLACEHOLDER.recovery_wrapped_private_key,
    "recovery_salt": ZK_PLACEHOLDER.recovery_salt,
}

_real_has_accounts = SqlAdministrationRepository.has_accounts


async def _always_allow(bucket: str, key: str, limit: int, window: int) -> bool:
    return True


class Instance:
    def __init__(self, client: AsyncClient, engine: AsyncEngine) -> None:
        self.client = client
        self.engine = engine
        self.created: list[uuid.UUID] = []
        # Whether `has_accounts` should answer "none yet", whatever the shared database holds.
        self.pretend_empty = True
        self.owner = f"owner-{uuid.uuid4().hex[:8]}@exemple-ghostcal.ch"

    async def sql(self, statement: str, **params: object) -> None:
        async with async_sessionmaker(self.engine)() as s:
            await s.execute(text(statement), params)
            await s.commit()

    async def register(self, email: str, token: str | None = None) -> Response:
        body: dict[str, object] = {
            "email": email,
            "name": email.split("@")[0],
            "password": PASSWORD,
            "zk_keys": ZK,
        }
        if token is not None:
            body["bootstrap_token"] = token
        response = await self.client.post("/v1/auth/register", json=body)
        if response.status_code == 201:
            self.created.append(uuid.UUID(response.json()["user_id"]))
        # Whatever the outcome, the answer never repeats the token.
        assert TOKEN not in response.text
        return response

    async def registration_open(self) -> bool:
        return (await self.client.get("/v1/auth/registration")).json()["open"]  # type: ignore[no-any-return]


@pytest_asyncio.fixture
async def instance(
    admin_engine: AsyncEngine, monkeypatch: pytest.MonkeyPatch
) -> AsyncIterator[Instance]:
    settings = get_settings()
    monkeypatch.setattr(auth_routes, "_breach_checker", NoBreachCheck())
    monkeypatch.setattr(ratelimit, "_allow", _always_allow)
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        inst = Instance(client, admin_engine)
        monkeypatch.setattr(settings, "admin_emails", inst.owner)
        monkeypatch.setattr(settings, "registration", "")
        monkeypatch.setattr(settings, "bootstrap_token", SecretStr(TOKEN))

        async def has_accounts(repo: SqlAdministrationRepository) -> bool:
            real = await _real_has_accounts(repo)
            return False if inst.pretend_empty else real

        monkeypatch.setattr(SqlAdministrationRepository, "has_accounts", has_accounts)
        await inst.sql("DELETE FROM instance_settings")
        try:
            yield inst
        finally:
            await inst.sql("DELETE FROM instance_settings")
            for user_id in inst.created:
                await inst.sql(
                    "DELETE FROM organizations WHERE id IN "
                    "(SELECT organization_id FROM memberships WHERE user_id = :u)",
                    u=user_id,
                )
                await inst.sql("DELETE FROM users WHERE id = :u", u=user_id)


def _code(response: Response) -> str:
    return response.json()["detail"]["code"]  # type: ignore[no-any-return]


async def test_the_first_account_needs_the_token_and_the_owner_address(
    instance: Instance,
) -> None:
    assert await instance.registration_open() is False

    for presented in (None, "wrong-" + "y" * 40, TOKEN[:-1]):
        refused = await instance.register(instance.owner, presented)
        assert refused.status_code == 403
        assert _code(refused) == "bootstrap_required"

    stranger = await instance.register("stranger@exemple-ghostcal.ch", TOKEN)
    assert stranger.status_code == 403
    assert _code(stranger) == "bootstrap_email"

    assert not instance.created
    first = await instance.register(instance.owner.upper(), TOKEN)
    assert first.status_code == 201, first.text


@pytest.mark.parametrize("pinned", ["open", "closed"])
async def test_while_bootstrapping_the_token_wins_over_a_pinned_switch(
    instance: Instance, monkeypatch: pytest.MonkeyPatch, pinned: str
) -> None:
    monkeypatch.setattr(get_settings(), "registration", pinned)
    assert await instance.registration_open() is False
    refused = await instance.register(instance.owner)
    assert _code(refused) == "bootstrap_required"
    assert (await instance.register(instance.owner, TOKEN)).status_code == 201


async def test_after_the_first_account_the_token_is_ignored_and_signup_closed(
    instance: Instance,
) -> None:
    assert (await instance.register(instance.owner, TOKEN)).status_code == 201
    instance.pretend_empty = False

    assert await instance.registration_open() is False
    other = f"later-{uuid.uuid4().hex[:8]}@exemple-ghostcal.ch"
    for presented in (None, TOKEN):
        refused = await instance.register(other, presented)
        assert refused.status_code == 403
        assert _code(refused) == "registration_closed"

    # The owner administers, and the view shows the state the sign-up path applies.
    await instance.sql(
        "UPDATE users SET email_verified_at = now() WHERE id = :u", u=instance.created[0]
    )
    login = await instance.client.post(
        "/v1/auth/login", json={"email": instance.owner, "password": PASSWORD}
    )
    auth = {"Authorization": f"Bearer {login.json()['access_token']}"}
    state = await instance.client.get("/v1/admin/registration", headers=auth)
    assert state.json() == {"open": False, "fixed": False}

    # Opening it from the view works as before.
    put = await instance.client.put("/v1/admin/registration", json={"open": True}, headers=auth)
    assert put.status_code == 200
    assert (await instance.register(other)).status_code == 201


async def test_without_the_variable_signup_stays_open_by_default(
    instance: Instance, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(get_settings(), "bootstrap_token", None)
    # Even on an "empty" instance: no token configured, no bootstrap.
    assert await instance.registration_open() is True
    email = f"plain-{uuid.uuid4().hex[:8]}@exemple-ghostcal.ch"
    assert (await instance.register(email)).status_code == 201


async def test_sso_cannot_create_the_first_account(
    instance: Instance, admin_engine: AsyncEngine
) -> None:
    email = f"oidc-{uuid.uuid4().hex[:8]}@exemple-ghostcal.ch"
    with pytest.raises(RegistrationClosed):
        async with db_session() as s:
            await _oidc_service(s).authenticate_oidc(
                provider="oidc",
                issuer=_ISSUER,
                subject=f"sub-{uuid.uuid4().hex[:10]}",
                email=email,
                name="Not The Owner",
                email_verified=True,
                registration=StoredRegistrationGate(
                    SqlAdministrationRepository(s),
                    None,
                    bootstrap_token=TOKEN,
                    admin_emails=(email,),
                ),
            )
    async with async_sessionmaker(admin_engine)() as s:
        count = (
            await s.execute(text("SELECT count(*) FROM users WHERE email = :e"), {"e": email})
        ).scalar()
    assert count == 0


# --------------------------------------------------------------------------------------------
# What the repository answers on its own
# --------------------------------------------------------------------------------------------


async def test_has_accounts_sees_through_rls_and_closes_behind_itself(
    instance: Instance, monkeypatch: pytest.MonkeyPatch
) -> None:
    instance.pretend_empty = False
    monkeypatch.setattr(get_settings(), "bootstrap_token", None)
    email = f"seen-{uuid.uuid4().hex[:8]}@exemple-ghostcal.ch"
    assert (await instance.register(email)).status_code == 201

    count = text("SELECT count(*) FROM users")
    async with db_session() as s:
        # The application role, unbound, sees no account at all: a naive count says "empty".
        assert (await s.execute(count)).scalar() == 0
        assert await _real_has_accounts(SqlAdministrationRepository(s)) is True
        # And nothing stays open for the rest of the transaction.
        assert (await s.execute(count)).scalar() == 0


async def test_the_first_signup_is_serialised(instance: Instance) -> None:
    probe = text("SELECT pg_try_advisory_xact_lock(hashtextextended('ghostcal:bootstrap', 0))")
    async with db_session() as first:
        await SqlAdministrationRepository(first).lock_bootstrap()
        async with db_session() as second:
            assert (await second.execute(probe)).scalar() is False
    # Released with the transaction that took it.
    async with db_session() as later:
        assert (await later.execute(probe)).scalar() is True
