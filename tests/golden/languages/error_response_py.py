from fastapi import FastAPI, HTTPException as Abort
from fastapi.responses import JSONResponse

app = FastAPI()

def misplaced_error():
    raise Abort(status_code=200, detail="Something failed")

def positional():
    raise Abort(204)

def proper_status():
    raise Abort(status_code=400, detail="Invalid record")

@app.exception_handler(ValueError)
def failed(request, error):
    return JSONResponse({"error": "Something failed"}, status_code=201)

@app.exception_handler(KeyError)
def correct(request, error):
    return JSONResponse({"error": "Missing record"}, status_code=404)

def outside_handler():
    return JSONResponse({"result": "OK"}, status_code=200)
