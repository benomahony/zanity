"""An Alembic revision. The tool calls upgrade() and downgrade() by name, once per file."""

revision = "0001"
down_revision = None


def upgrade():
    return "create orders"


def downgrade():
    return "drop orders"


def apply_changes():
    return 1
