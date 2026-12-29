"""An Alembic revision. Every revision defines the same two hooks."""

revision: str = "0002"
down_revision: str | None = "0001"


def upgrade():
    return "add users"


def downgrade():
    return "drop users"


def apply_changes():
    return 2
