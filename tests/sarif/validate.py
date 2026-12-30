"""Check the SARIF log a path names against the published SARIF 2.1.0 schema beside this file.

The schema is draft-04 JSON Schema and uses few of its keywords, so they are checked here rather
than by a package the tests would have to install. A keyword this does not know is an error, so a
newer schema cannot be half checked. Prints one line per problem and exits 1 when there is any.
"""

import json
import re
import sys
from pathlib import Path

SCHEMA = Path(__file__).with_name("sarif-schema-2.1.0.json")
TYPES = {
    "object": dict,
    "array": list,
    "string": str,
    "boolean": bool,
    "integer": int,
    "number": (int, float),
    "null": type(None),
}
NOTES = {"$schema", "id", "title", "description", "default", "definitions", "format"}


def is_type(value: object, names: str | list) -> bool:
    """Whether a JSON value has a type a schema names; true and false are not numbers."""
    allowed = names if isinstance(names, list) else [names]
    if isinstance(value, bool):
        return "boolean" in allowed
    return any(isinstance(value, TYPES[name]) for name in allowed)


def check_object(value: dict, schema: dict, where: str) -> list:
    """The parts of an object still to check, as (value, schema, where), and its own problems."""
    known = schema.get("properties", {})
    extra = schema.get("additionalProperties", True)
    problems = [f"{where}: missing {name}" for name in schema.get("required", []) if name not in value]
    parts = []
    for name, item in value.items():
        if name in known:
            parts.append((item, known[name], f"{where}.{name}"))
        elif extra is False:
            problems.append(f"{where}: unknown property {name}")
        elif isinstance(extra, dict):
            parts.append((item, extra, f"{where}.{name}"))
    return [parts, problems]


def check_array(value: list, schema: dict, where: str) -> list:
    """The items of an array still to check, and its own problems."""
    problems = []
    if len(value) < schema.get("minItems", 0):
        problems.append(f"{where}: {len(value)} items, fewer than {schema['minItems']}")
    distinct = {json.dumps(item, sort_keys=True) for item in value}
    if schema.get("uniqueItems") and len(distinct) < len(value):
        problems.append(f"{where}: repeats an item")
    items = schema.get("items")
    parts = [(item, items, f"{where}[{at}]") for at, item in enumerate(value)] if items else []
    return [parts, problems]


def check_scalar(value: object, schema: dict, where: str) -> list:
    """The problems of a value on its own: its choices, pattern and range."""
    problems = []
    if "enum" in schema and value not in schema["enum"]:
        problems.append(f"{where}: {value!r} is not one of {schema['enum']}")
    if "pattern" in schema and isinstance(value, str) and not re.search(schema["pattern"], value):
        problems.append(f"{where}: {value!r} does not match {schema['pattern']}")
    if "minimum" in schema and value < schema["minimum"]:
        problems.append(f"{where}: {value} is below {schema['minimum']}")
    if "maximum" in schema and value > schema["maximum"]:
        problems.append(f"{where}: {value} is above {schema['maximum']}")
    return problems


KEYWORDS = NOTES | {
    "$ref", "type", "enum", "pattern", "minimum", "maximum", "minItems", "uniqueItems", "items",
    "properties", "required", "additionalProperties", "anyOf", "oneOf",
}


def problems_of(value: object, schema: dict, root: dict) -> list:
    """Every way `value` breaks `schema`, whose references point into `root`."""
    problems = []
    pending = [(value, schema, "log")]
    while pending:
        value, schema, where = pending.pop()
        if "$ref" in schema:
            schema = root["definitions"][schema["$ref"].removeprefix("#/definitions/")]
        unknown = set(schema) - KEYWORDS
        assert not unknown, f"the schema uses {sorted(unknown)} at {where}; teach validate.py to check them"
        if "type" in schema and not is_type(value, schema["type"]):
            problems.append(f"{where}: {value!r} is not of type {schema['type']}")
            continue
        problems += check_scalar(value, schema, where)
        checks = {dict: check_object, list: check_array}
        if type(value) in checks:
            parts, found = checks[type(value)](value, schema, where)
            pending += parts
            problems += found
        for choice, enough in (("anyOf", lambda count: count >= 1), ("oneOf", lambda count: count == 1)):
            if choice not in schema:
                continue
            # The schema's choices only list properties that must be present.
            assert all(set(option) == {"required"} for option in schema[choice]), f"{choice} at {where} is not a choice of required properties"
            count = sum(all(name in value for name in option["required"]) for option in schema[choice])
            if not enough(count):
                problems.append(f"{where}: matches {count} of the choices in {choice}")
    return problems


if __name__ == "__main__":
    published = json.loads(SCHEMA.read_text())
    found = problems_of(json.loads(Path(sys.argv[1]).read_text()), published, published)
    for problem in found:
        print(problem)
    sys.exit(1 if found else 0)
