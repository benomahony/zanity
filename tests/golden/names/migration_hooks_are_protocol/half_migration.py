"""Defines revision but not down_revision, so it is not an Alembic revision."""

revision = "0003"


def upgrade():
    return "not a revision file"
