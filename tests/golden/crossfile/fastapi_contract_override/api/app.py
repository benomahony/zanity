from fastapi import FastAPI

app = FastAPI()

app.openapi = lambda: {"openapi": "3.1.0", "info": {}, "paths": {}}
