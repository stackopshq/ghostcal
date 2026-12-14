"""La page de réservation personnelle /u/{identifiant}, sous RLS, contre un vrai PostgreSQL."""

from __future__ import annotations

import uuid
from collections.abc import AsyncIterator

import pytest
import pytest_asyncio
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncEngine, async_sessionmaker

from ghostcal.application.event_types import EventTypeInput, create_event_type
from ghostcal.infrastructure.db import models
from ghostcal.infrastructure.db.event_types_repository import SqlEventTypesRepository
from ghostcal.infrastructure.db.personal_page import ensure_booking_handle, personal_page
from ghostcal.infrastructure.db.session import db_session, org_session

pytestmark = pytest.mark.integration


@pytest_asyncio.fixture
async def deux_orgs(admin_engine: AsyncEngine) -> AsyncIterator[dict[str, object]]:
    """Clara dans deux organisations, et Kevin avec elle dans la première."""
    suffix = uuid.uuid4().hex[:8]
    maker = async_sessionmaker(admin_engine, expire_on_commit=False)
    async with maker() as s:
        perso = models.Organization(name="Perso", slug=f"perso-{suffix}")
        travail = models.Organization(name="Travail", slug=f"travail-{suffix}")
        clara = models.User(email=f"c-{suffix}@example.com", name=f"Clara {suffix}", timezone="UTC")
        kevin = models.User(email=f"k-{suffix}@example.com", name=f"Kevin {suffix}", timezone="UTC")
        s.add_all([perso, travail, clara, kevin])
        await s.flush()
        s.add_all(
            [
                models.Membership(organization_id=perso.id, user_id=clara.id, role="owner"),
                models.Membership(organization_id=perso.id, user_id=kevin.id, role="member"),
                models.Membership(organization_id=travail.id, user_id=clara.id, role="owner"),
            ]
        )
        await s.commit()
        ids: dict[str, object] = {
            "perso": perso.id,
            "travail": travail.id,
            "perso_slug": perso.slug,
            "travail_slug": travail.slug,
            "clara": clara.id,
            "kevin": kevin.id,
            "suffix": suffix,
        }
    try:
        yield ids
    finally:
        async with maker() as s:
            for o in ("perso", "travail"):
                await s.execute(text("DELETE FROM organizations WHERE id = :o"), {"o": ids[o]})
            for u in ("clara", "kevin"):
                await s.execute(text("DELETE FROM users WHERE id = :u"), {"u": ids[u]})
            await s.commit()


async def _type(org: uuid.UUID, owner: uuid.UUID, titre: str, *, actif: bool = True) -> None:
    async with org_session(org) as session:
        await create_event_type(
            SqlEventTypesRepository(session, org),
            owner,
            EventTypeInput(title=titre, duration_min=30, slot_interval_min=30, active=actif),
        )


async def test_la_page_ne_montre_que_les_types_ouverts_de_la_personne(
    deux_orgs: dict[str, object],
) -> None:
    perso, travail = deux_orgs["perso"], deux_orgs["travail"]
    clara, kevin = deux_orgs["clara"], deux_orgs["kevin"]
    assert isinstance(perso, uuid.UUID) and isinstance(travail, uuid.UUID)
    assert isinstance(clara, uuid.UUID) and isinstance(kevin, uuid.UUID)
    await _type(perso, clara, "Visio")
    await _type(travail, clara, "Entretien")
    await _type(perso, clara, "Fermé", actif=False)
    await _type(perso, kevin, "Type de Kevin")

    async with db_session() as session:
        identifiant = await ensure_booking_handle(session, clara)
    assert identifiant == f"clara-{deux_orgs['suffix']}"
    async with db_session() as session:
        assert await ensure_booking_handle(session, clara) == identifiant

    async with db_session() as session:
        page = await personal_page(session, identifiant)
    assert page is not None
    assert page.name == f"Clara {deux_orgs['suffix']}"
    assert [(t.title, t.organization_slug) for t in page.event_types] == [
        ("Visio", deux_orgs["perso_slug"]),
        ("Entretien", deux_orgs["travail_slug"]),
    ]


async def test_un_identifiant_inconnu_ne_donne_rien(deux_orgs: dict[str, object]) -> None:
    async with db_session() as session:
        assert await personal_page(session, f"personne-{uuid.uuid4().hex}") is None


async def test_un_nom_deja_pris_recoit_un_suffixe(
    deux_orgs: dict[str, object], admin_engine: AsyncEngine
) -> None:
    clara = deux_orgs["clara"]
    assert isinstance(clara, uuid.UUID)
    maker = async_sessionmaker(admin_engine, expire_on_commit=False)
    async with maker() as s:
        homonyme = models.User(
            email=f"h-{deux_orgs['suffix']}@example.com",
            name=f"Clara {deux_orgs['suffix']}",
            timezone="UTC",
        )
        s.add(homonyme)
        await s.commit()
        hid = homonyme.id
    try:
        async with db_session() as session:
            premier = await ensure_booking_handle(session, clara)
        async with db_session() as session:
            second = await ensure_booking_handle(session, hid)
        assert premier == f"clara-{deux_orgs['suffix']}"
        assert second.startswith(premier + "-") and second != premier
    finally:
        async with maker() as s:
            await s.execute(text("DELETE FROM users WHERE id = :u"), {"u": hid})
            await s.commit()
