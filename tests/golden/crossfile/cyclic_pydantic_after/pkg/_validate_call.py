"""The one remaining dependency points at the schema module."""
from ._generate_schema import GenerateSchema, ValidateType

def schema_for_call():
    return GenerateSchema()
