"""Ordinary application code: nothing calls upgrade() here by name, so it is a chosen name."""


def upgrade(plan):
    return plan.next_tier
