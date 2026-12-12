"""jusqu'à trois rappels par événement

``calendar_events.extra_reminder_minutes`` porte les rappels qui suivent ``reminder_minutes`` (deux
au plus, l'application y veille). Le premier reste dans sa colonne : un client qui ne connaît que
le champ unique le lit et l'écrit encore.

Le verrou d'envoi devient (événement, occurrence, avance) : avec une seule avance, (événement,
occurrence) suffisait ; avec trois, le premier envoi bloquerait les deux autres. Les verrous déjà
posés reçoivent l'avance de leur événement, pour qu'aucun rappel déjà parti ne reparte.

``reminder_calendar_events()`` change de forme (une colonne de plus) : elle est recréée, pas
remplacée. ``claim_calendar_event_reminder`` prend l'avance et garde le lien à l'organisation posé
par b6d0f2a17c94.

Revision ID: c3e7a9d1f204
Revises: b8e3f1a6c2d4
Create Date: 2026-12-12 21:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "c3e7a9d1f204"
down_revision: str | Sequence[str] | None = "b8e3f1a6c2d4"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_GRANT = (
    "DO $$ BEGIN IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ghostcal_app') "
    "THEN GRANT EXECUTE ON FUNCTION {fn} TO ghostcal_app; END IF; END $$;"
)


def _proteger(fn: str) -> None:
    op.execute(f"REVOKE ALL ON FUNCTION {fn} FROM PUBLIC")
    op.execute(_GRANT.format(fn=fn))


def _evenements(avec_suivants: bool) -> None:
    op.execute("DROP FUNCTION IF EXISTS reminder_calendar_events()")
    colonne = ", extra_reminder_minutes int[]" if avec_suivants else ""
    valeur = ", e.extra_reminder_minutes" if avec_suivants else ""
    op.execute(
        f"""
        CREATE FUNCTION reminder_calendar_events()
        RETURNS TABLE(
            event_id uuid, organization_id uuid, owner_email text, owner_timezone text,
            start_at timestamptz, end_at timestamptz, timezone text, rrule text,
            exdates jsonb, reminder_minutes int{colonne}
        )
        LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public
        AS $$
            SELECT e.id, e.organization_id, u.email, u.timezone,
                   e.start_at, e.end_at, e.timezone, e.rrule, e.exdates, e.reminder_minutes{valeur}
            FROM calendar_events e
            JOIN users u ON u.id = e.owner_id
            WHERE e.reminder_minutes IS NOT NULL
              AND (e.rrule IS NOT NULL OR e.end_at > now())
        $$;
        """
    )
    _proteger("reminder_calendar_events()")


def upgrade() -> None:
    op.add_column(
        "calendar_events",
        sa.Column(
            "extra_reminder_minutes",
            postgresql.ARRAY(sa.Integer()),
            server_default="{}",
            nullable=False,
        ),
    )

    op.add_column(
        "calendar_event_reminders",
        sa.Column("minutes_before", sa.Integer(), server_default="0", nullable=False),
    )
    op.execute(
        "UPDATE calendar_event_reminders r SET minutes_before = e.reminder_minutes "
        "FROM calendar_events e WHERE e.id = r.event_id AND e.reminder_minutes IS NOT NULL"
    )
    op.drop_constraint(
        "uq_calendar_event_reminders_event_id", "calendar_event_reminders", type_="unique"
    )
    op.create_unique_constraint(
        "uq_calendar_event_reminders_event_id",
        "calendar_event_reminders",
        ["event_id", "occurrence_start", "minutes_before"],
    )

    _evenements(avec_suivants=True)

    op.execute("DROP FUNCTION IF EXISTS claim_calendar_event_reminder(uuid, uuid, timestamptz)")
    op.execute(
        """
        CREATE FUNCTION claim_calendar_event_reminder(
            p_event_id uuid, p_organization_id uuid, p_occurrence_start timestamptz,
            p_minutes_before int
        ) RETURNS boolean
        LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public
        AS $$
        DECLARE
            v_count int;
        BEGIN
            INSERT INTO calendar_event_reminders
                (organization_id, event_id, occurrence_start, minutes_before)
            SELECT p_organization_id, p_event_id, p_occurrence_start, p_minutes_before
            WHERE EXISTS (
                SELECT 1 FROM calendar_events
                WHERE id = p_event_id AND organization_id = p_organization_id
            )
            ON CONFLICT (event_id, occurrence_start, minutes_before) DO NOTHING;
            GET DIAGNOSTICS v_count = ROW_COUNT;
            RETURN v_count > 0;
        END
        $$;
        """
    )
    _proteger("claim_calendar_event_reminder(uuid, uuid, timestamptz, int)")


def downgrade() -> None:
    op.execute(
        "DROP FUNCTION IF EXISTS claim_calendar_event_reminder(uuid, uuid, timestamptz, int)"
    )
    op.execute(
        "DELETE FROM calendar_event_reminders a USING calendar_event_reminders b "
        "WHERE a.event_id = b.event_id AND a.occurrence_start = b.occurrence_start "
        "AND a.ctid > b.ctid"
    )
    op.drop_constraint(
        "uq_calendar_event_reminders_event_id", "calendar_event_reminders", type_="unique"
    )
    op.create_unique_constraint(
        "uq_calendar_event_reminders_event_id",
        "calendar_event_reminders",
        ["event_id", "occurrence_start"],
    )
    op.drop_column("calendar_event_reminders", "minutes_before")
    op.execute(
        """
        CREATE FUNCTION claim_calendar_event_reminder(
            p_event_id uuid, p_organization_id uuid, p_occurrence_start timestamptz
        ) RETURNS boolean
        LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog, public
        AS $$
        DECLARE
            v_count int;
        BEGIN
            INSERT INTO calendar_event_reminders (organization_id, event_id, occurrence_start)
            SELECT p_organization_id, p_event_id, p_occurrence_start
            WHERE EXISTS (
                SELECT 1 FROM calendar_events
                WHERE id = p_event_id AND organization_id = p_organization_id
            )
            ON CONFLICT (event_id, occurrence_start) DO NOTHING;
            GET DIAGNOSTICS v_count = ROW_COUNT;
            RETURN v_count > 0;
        END
        $$;
        """
    )
    _proteger("claim_calendar_event_reminder(uuid, uuid, timestamptz)")
    _evenements(avec_suivants=False)
    op.drop_column("calendar_events", "extra_reminder_minutes")
