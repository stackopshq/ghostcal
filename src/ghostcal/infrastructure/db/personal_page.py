"""La page de réservation personnelle, /u/{identifiant}.

Deux opérations, chacune sous les politiques de d5a8c3e1f907 : attribuer son
identifiant à un compte (le compte lui-même, déclaré par `bind_user`), et lire la
page d'un identifiant (un visiteur anonyme, qui déclare l'identifiant puis le compte
trouvé). Aucune fonction SECURITY DEFINER : sous FORCE ROW LEVEL SECURITY elles ne
voient rien (voir `session.bind_user`).
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass

from sqlalchemy import select, text, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from ghostcal.domain.slug import handle_base, slugify
from ghostcal.infrastructure.db import models
from ghostcal.infrastructure.db.session import bind_user

_ESSAIS = 5


@dataclass(frozen=True)
class PersonalEventType:
    organization_slug: str
    slug: str
    title: str
    description: str | None
    duration_min: int
    location_type: str


@dataclass(frozen=True)
class PersonalPage:
    name: str
    event_types: list[PersonalEventType]


async def ensure_booking_handle(session: AsyncSession, user_id: uuid.UUID) -> str:
    """L'identifiant du compte, attribué s'il n'en a pas encore.

    Le nom nu d'abord (« clara-allioli »), puis avec un suffixe aléatoire s'il est
    pris. Chaque essai dans son propre point de reprise : un conflit d'unicité
    n'annule pas la transaction de l'appelant.
    """
    await bind_user(session, user_id)
    ligne = (
        await session.execute(
            select(models.User.booking_handle, models.User.name).where(models.User.id == user_id)
        )
    ).one()
    if ligne.booking_handle:
        return str(ligne.booking_handle)
    base = handle_base(ligne.name)
    for essai in range(_ESSAIS):
        candidat = base if essai == 0 else slugify(base, max_length=60, fallback="agenda")
        try:
            async with session.begin_nested():
                await session.execute(
                    update(models.User)
                    .where(models.User.id == user_id, models.User.booking_handle.is_(None))
                    .values(booking_handle=candidat)
                )
        except IntegrityError:
            continue
        return candidat
    raise RuntimeError("no free booking handle")


async def personal_page(session: AsyncSession, handle: str) -> PersonalPage | None:
    """Les types ouverts du compte qui porte cet identifiant, ou None s'il n'existe pas."""
    await session.execute(
        text("SELECT set_config('app.public_lookup_handle', :h, true)"), {"h": handle}
    )
    compte = (
        await session.execute(
            select(models.User.id, models.User.name).where(
                models.User.booking_handle == handle, models.User.suspended_at.is_(None)
            )
        )
    ).one_or_none()
    if compte is None:
        return None
    await session.execute(
        text("SELECT set_config('app.public_lookup_owner', :o, true)"), {"o": str(compte.id)}
    )
    lignes = (
        await session.execute(
            select(models.EventType, models.Organization.slug)
            .join(models.Organization, models.Organization.id == models.EventType.organization_id)
            .where(models.EventType.owner_id == compte.id, models.EventType.active.is_(True))
            .order_by(models.EventType.created_at)
        )
    ).all()
    return PersonalPage(
        name=compte.name,
        event_types=[
            PersonalEventType(
                organization_slug=org_slug,
                slug=et.slug,
                title=et.title,
                description=et.description,
                duration_min=et.duration_min,
                location_type=et.location_type,
            )
            for et, org_slug in lignes
        ],
    )
