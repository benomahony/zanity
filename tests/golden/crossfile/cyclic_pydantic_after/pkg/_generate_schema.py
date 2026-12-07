"""The shared validation types live with the schema, as in upstream's fix."""
ValidateType = int
SUPPORTED = (int,)

class GenerateSchema:
    def accepts(self, candidate):
        return isinstance(candidate, SUPPORTED)
