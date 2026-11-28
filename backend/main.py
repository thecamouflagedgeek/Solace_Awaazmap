import os
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.responses import JSONResponse

from config import APP_NAME
from migrations import ensure_account_schema
from routes import auth, contacts, emergency, journeys, profiles, voice


@asynccontextmanager
async def lifespan(app):
    ensure_account_schema()
    yield


app = FastAPI(title=APP_NAME, lifespan=lifespan)
ACCOUNT_PATHS = ("/api/auth", "/api/profiles", "/api/contacts", "/api/medical-id", "/api/consent")

for module in (auth, contacts, emergency, journeys, profiles, voice):
    app.include_router(module.router, prefix="/api")


@app.exception_handler(RequestValidationError)
async def validation_error(request: Request, error: RequestValidationError):
    if not request.url.path.startswith(ACCOUNT_PATHS):
        return await request_validation_exception_handler(request, error)
    return JSONResponse(status_code=422, content={"detail": [
        {"loc": item["loc"], "msg": "Invalid value", "type": item["type"]}
        for item in error.errors()
    ]})


@app.middleware("http")
async def private_responses(request: Request, call_next):
    private = request.url.path.startswith(ACCOUNT_PATHS)
    if private and os.getenv("APP_ENV", "").lower() == "production" and request.url.scheme != "https":
        return JSONResponse(status_code=400, content={"detail": "HTTPS required"})
    response = await call_next(request)
    if private:
        response.headers["Cache-Control"] = "no-store"
    return response


@app.get("/api/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "awaazmap"}
