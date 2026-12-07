import json as decoder
from pydantic import BaseModel


class Order(BaseModel):
    count: int


def from_external_bytes(payload: str) -> Order:
    return Order.model_construct(**decoder.loads(payload))


def validated(payload: str) -> Order:
    return Order.model_validate(decoder.loads(payload))


def deliberate_trusted_values() -> Order:
    return Order.model_construct(count=3)


def unknown_decoder(payload: str) -> Order:
    return Order.model_construct(**other.loads(payload))


def from_locally_decoded(payload: str) -> Order:
    decoded = decoder.loads(payload)
    Order.model_construct(**decoded)
    return Order(count=0)


def rebuild_trusted_model(already_validated: Order) -> Order:
    return Order.model_construct(**already_validated.model_dump())
