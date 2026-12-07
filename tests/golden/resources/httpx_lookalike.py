from internal import Client
import httpx as real_httpx


def unrelated() -> None:
    Client()
    object.Client()


def external_consumer() -> None:
    use(real_httpx.Client())


def shadowed(real_httpx) -> None:
    real_httpx.Client()
