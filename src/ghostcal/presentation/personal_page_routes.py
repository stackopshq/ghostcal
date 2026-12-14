"""La page de réservation personnelle, publique : GET /v1/users/{identifiant}/event-types."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException

from ghostcal.config import get_settings
from ghostcal.infrastructure.db.personal_page import personal_page
from ghostcal.infrastructure.db.session import db_session
from ghostcal.infrastructure.ratelimit import rate_limit
from ghostcal.presentation.schemas import PersonalEventTypeOut, PersonalPageOut

_settings = get_settings()

router = APIRouter(
    prefix="/v1/users",
    tags=["scheduling"],
    dependencies=[Depends(rate_limit("booking", _settings.booking_rate_limit_per_minute))],
)


@router.get("/{handle}/event-types", response_model=PersonalPageOut)
async def read_personal_page(handle: str) -> PersonalPageOut:
    async with db_session() as session:
        page = await personal_page(session, handle)
    if page is None:
        raise HTTPException(status_code=404, detail="unknown booking page")
    return PersonalPageOut(
        name=page.name,
        event_types=[PersonalEventTypeOut(**vars(e)) for e in page.event_types],
    )
