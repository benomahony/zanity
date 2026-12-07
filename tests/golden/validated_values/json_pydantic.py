import json as decoder
from typing import cast as typed
from pydantic import BaseModel


class Order(BaseModel):
    count: int


def asserted(raw: str) -> Order:
    return typed(Order, decoder.loads(raw))


def validated(raw: str) -> Order:
    return Order.model_validate(decoder.loads(raw))
