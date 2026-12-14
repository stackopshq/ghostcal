"""page de réservation personnelle : /u/{identifiant}

Le lien qu'on envoie pour se faire réserver est celui d'une personne, pas de son
organisation : la page d'une organisation montrait aussi les types de ses autres
membres (décision de Kevin, 14 décembre 2026). Chaque compte reçoit un identifiant
public, `booking_handle`, et la page `/u/{identifiant}` liste ses seuls types
ouverts, dans toutes ses organisations ; chacun garde son adresse
`/{organisation}/{type}`.

Même doctrine que `organizations_slug_lookup` (a9c2e4f61b83) : **l'appelant
déclare, la politique vérifie**. L'application déclare l'identifiant qu'elle
résout (`app.public_lookup_handle`), puis le compte trouvé
(`app.public_lookup_owner`). Seule la ligne `users` portant exactement cet
identifiant devient lisible, puis les types **ouverts** de ce compte et les
organisations qui les portent, en lecture seule. Aucune énumération : il faut
présenter l'identifiant, qui est l'adresse elle-même.

Revision ID: d5a8c3e1f907
Revises: c3e7a9d1f204
"""

from __future__ import annotations

import sqlalchemy as sa
from alembic import op

revision = "d5a8c3e1f907"
down_revision = "c3e7a9d1f204"
branch_labels = None
depends_on = None

_HANDLE = "NULLIF(current_setting('app.public_lookup_handle', true), '')"
_OWNER = "NULLIF(current_setting('app.public_lookup_owner', true), '')::uuid"


def upgrade() -> None:
    op.add_column("users", sa.Column("booking_handle", sa.String(100), nullable=True))
    op.create_unique_constraint("uq_users_booking_handle", "users", ["booking_handle"])
    op.execute(
        f"""
        CREATE POLICY users_handle_lookup ON users
            FOR SELECT
            USING (booking_handle = {_HANDLE})
        """
    )
    op.execute(
        f"""
        CREATE POLICY event_types_owner_lookup ON event_types
            FOR SELECT
            USING (active AND owner_id = {_OWNER})
        """
    )
    op.execute(
        f"""
        CREATE POLICY organizations_owner_lookup ON organizations
            FOR SELECT
            USING (
                id IN (
                    SELECT organization_id FROM event_types
                    WHERE active AND owner_id = {_OWNER}
                )
            )
        """
    )


def downgrade() -> None:
    op.execute("DROP POLICY IF EXISTS organizations_owner_lookup ON organizations")
    op.execute("DROP POLICY IF EXISTS event_types_owner_lookup ON event_types")
    op.execute("DROP POLICY IF EXISTS users_handle_lookup ON users")
    op.drop_constraint("uq_users_booking_handle", "users", type_="unique")
    op.drop_column("users", "booking_handle")
