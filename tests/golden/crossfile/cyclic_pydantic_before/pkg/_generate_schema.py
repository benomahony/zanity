"""Schema code imports names that the validation module owns."""
from ._validate_call import SUPPORTED, ValidateType

class GenerateSchema:
    def accepts(self, candidate):
        return isinstance(candidate, SUPPORTED)
