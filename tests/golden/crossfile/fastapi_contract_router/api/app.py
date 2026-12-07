from fastapi import FastAPI, APIRouter

app = FastAPI()

app.include_router(APIRouter(responses={201: {"description": "Created"}}))
