import httpx
import httpx as network
from httpx import Client
from httpx import AsyncClient as AsyncTransport


def dropped() -> None:
    httpx.Client()


async def dropped_async() -> None:
    AsyncTransport()


def canonical_factory_leak() -> None:
    owned = network.Client()  # The wrapper neither closes nor returns the client.


def direct_binding_leak() -> None:
    owned = Client()


def managed() -> None:
    with httpx.Client() as client:
        client.get("/")


async def managed_async() -> None:
    async with AsyncTransport() as client:
        await client.get("/")


def explicitly_closed() -> None:
    client = Client()
    client.close()


async def explicitly_closed_async() -> None:
    client = AsyncTransport()
    await client.aclose()


def cleaned_in_finally() -> None:
    client = network.Client()
    try:
        client.get("/")
    finally:
        client.close()


def transfer() -> httpx.Client:
    return httpx.Client()


def return_local() -> httpx.Client:
    owned = Client()
    return owned


def store_through_owner(owner) -> None:
    owner.client = Client()


def shared_client(client: httpx.Client) -> httpx.Client:
    return client


def cache_shared() -> None:
    global previously_shared
    previously_shared = Client()


def cache_nonlocal() -> None:
    existing = None

    def replace() -> None:
        nonlocal existing
        existing = network.Client()

    replace()


httpx.AsyncClient()  # A module-level handle is also discarded immediately.


def transfer_by_closure(store) -> None:
    def borrow_later() -> httpx.Client:
        return client_for_later

    store(borrow_later)
    client_for_later = httpx.Client()
