from fastapi.responses import JSONResponse

from .app import app


@app.post("/orders", status_code=200)
def create_order():
    return JSONResponse({"state": "created"}, status_code=201)


def extension_route():
    return "/orders"


@app.post(extension_route(), responses={201: {"description": "Created"}})
def extend_orders():
    return JSONResponse({"state": "created"}, status_code=201)
