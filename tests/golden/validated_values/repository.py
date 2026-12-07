from pydantic import BaseModel


class Order(BaseModel):
    count: int


class Repository:
    def save(self, value: Order) -> None:
        print(value)


def creates_order(payload: dict, repository: Repository) -> None:
    Order.model_validate(payload)
    repository.save(payload)


def correct(payload: dict, repository: Repository) -> None:
    checked = Order.model_validate(payload)
    repository.save(checked)


def unknown_sink(payload: dict, untyped) -> None:
    Order.model_validate(payload)
    untyped.save(payload)
