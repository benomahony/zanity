import requests

def earlier_binding():
    requests = adapter()
    return requests.get(url)

def later_binding():
    response = requests.get(url)
    requests = adapter()
    return response

def imported_again():
    import unrelated as requests
    return requests.get(url)

def explicit_unknown_options():
    return requests.get(url, timeout=None, **options)

def unnamed(httpx):
    return httpx.get(url, timeout=None)
