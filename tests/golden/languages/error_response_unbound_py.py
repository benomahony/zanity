class HTTPException(Exception):
    def __init__(self, status_code):
        self.status_code = status_code

def application_specific():
    raise HTTPException(status_code=200)
