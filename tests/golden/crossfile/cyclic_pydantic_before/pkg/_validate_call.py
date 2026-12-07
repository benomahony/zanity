"""Reduced from Pydantic's real reciprocal imports before its validate_call fix."""
from . import _generate_schema

def schema_for_call():
    return _generate_schema.GenerateSchema()

ValidateType = int
SUPPORTED = (int,)
