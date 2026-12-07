import requests
from app.reexports import *

def maybe_from_a_reexport(url):
    return requests.get(url)
