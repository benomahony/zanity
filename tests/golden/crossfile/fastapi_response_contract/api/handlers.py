from fastapi.responses import JSONResponse

from .app import app


@app.post("/orders", status_code=200)
def create_order():
    return JSONResponse({"state": "created"}, status_code=201)

@app.post("/approved-orders", status_code=200, responses={201: {"description": "Created"}})
def create_approved_order():
    return JSONResponse({"state": "created"}, status_code=201)


@app.post("/in-range", responses={"2XX": {"description": "Success"}})
def create_with_range():
    return JSONResponse({"state": "created"}, status_code=201)


def response_catalogue():
    return {201: {"description": "Created"}}


@app.post("/computed", responses=response_catalogue())
def create_computed_order():
    return JSONResponse({"state": "created"}, status_code=201)


def payload(status_code):
    return {"status": status_code}


@app.get("/nested-keyword")
def nested_keyword():
    return JSONResponse(payload(status_code=201), 200)
