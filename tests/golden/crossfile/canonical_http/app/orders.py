import requests as req
from httpx import get as raw_get
from app.transport import get as approved

def run(url):
    req.get(url)
    raw_get(url)
    approved(url)

def shadowed(req, raw_get, url):
    req.get(url)
    raw_get(url)

def later_binding(url):
    req.get(url)
    req = approved
    return req

import requests
def direct(url):
    requests.get(url)
