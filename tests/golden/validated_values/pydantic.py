from pydantic import BaseModel as Model


class Order(Model):
    count: int


def consume(value: Order) -> int:
    return value.count


def sends_raw(payload: dict) -> int:
    Order.model_validate(payload)
    consume(payload)
    return 0


def returns_raw(payload: dict) -> Order:
    Order.model_validate(payload)
    return payload


def sends_normalized(payload: dict) -> int:
    checked = Order.model_validate(payload)
    consume(checked)
    return 0


def deliberately_checks_only(payload: dict) -> None:
    Order.model_validate(payload)
    print(payload)


def returns_normalized(payload: dict) -> Order:
    return Order.model_validate(payload)


def not_same_payload(payload: dict, other: Order) -> int:
    Order.model_validate(payload)
    consume(other)
    return 0


def intervening_rebinding(payload: dict) -> int:
    Order.model_validate(payload)
    payload = Order.model_validate(payload)
    consume(payload)
    return 0
