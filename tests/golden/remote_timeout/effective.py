import requests as req
import httpx as hx
import httpx2

req.get(url)
req.put(url, timeout=None)
req.post(url, timeout=(2, 5))
req.delete(url, **options)
hx.get(url)
hx.get(url, timeout=None)
hx.Client(timeout=None)
hx.stream("GET", url, timeout=None)
httpx2.get(url, timeout=None)
httpx2.Client(timeout=5).get(url)

def unrelated(req):
    return req.get(url)

def bounded_client(client):
    return client.get(url)

with hx.Client(timeout=5) as client:
    client.get(url)
