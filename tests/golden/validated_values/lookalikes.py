from pydantic import BaseModel as RealBase
from other import BaseModel


class Unrelated(BaseModel):
    count: int


class Verified(RealBase):
    count: int


def use_unrelated(value: Unrelated) -> None:
    print(value)


def lookalike(payload: dict) -> None:
    Unrelated.model_validate(payload)
    use_unrelated(payload)


def external_receiver(payload: dict) -> None:
    factory.model_validate(payload)
    use_unrelated(payload)


def consume_shadowed(value: Verified) -> None:
    print(value)


def local_shadow(payload: dict, consume_shadowed) -> None:
    Verified.model_validate(payload)
    consume_shadowed(payload)
