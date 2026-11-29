import importlib
import os
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.exceptions import RequestValidationError
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.responses import JSONResponse

import config
from config import APP_NAME
from database import init_db
from routes import account_profiles, assistant, auth, contacts, emergency, journeys, voice
from services.graph_store import GraphStore
from services.transit_planner import TransitNetwork
from scripts.bootstrap import seed_bundled_reference_data


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    seed_bundled_reference_data()
    app.state.graph_store = GraphStore()
    app.state.graph_ready = app.state.graph_store.ready
    app.state.transit = TransitNetwork.load()
    yield


app = FastAPI(
    title=APP_NAME,
    lifespan=lifespan
)


ACCOUNT_PATHS = (
    "/api/auth",
    "/api/profiles",
    "/api/contacts",
    "/api/medical-id",
    "/api/consent",
    "/api/assistant",
)


# Register API routes
for module in (
    auth,
    assistant,
    contacts,
    emergency,
    journeys,
    account_profiles,
    voice,
):
    app.include_router(module.router, prefix="/api")


# Member 1 routers already carry the full /api/... prefix.
for name in ("profiles", "navigation", "landmarks", "destinations", "facilities", "infrastructure", "transport", "transit"):
    app.include_router(importlib.import_module(f"routes.{name}").router)


# Validation error handler
@app.exception_handler(RequestValidationError)
async def validation_error(
    request: Request,
    error: RequestValidationError
):
    if not request.url.path.startswith(ACCOUNT_PATHS):
        return await request_validation_exception_handler(
            request,
            error
        )

    return JSONResponse(
        status_code=422,
        content={
            "detail": [
                {
                    "loc": item["loc"],
                    "msg": "Invalid value",
                    "type": item["type"],
                }
                for item in error.errors()
            ]
        },
    )


# Privacy and HTTPS enforcement
@app.middleware("http")
async def private_responses(request: Request, call_next):
    private = request.url.path.startswith(ACCOUNT_PATHS)

    if (
        private
        and os.getenv("APP_ENV", "").lower() == "production"
        and request.url.scheme != "https"
    ):
        return JSONResponse(
            status_code=400,
            content={"detail": "HTTPS required"},
        )

    response = await call_next(request)

    if private:
        response.headers["Cache-Control"] = "no-store"

    return response


# CORS configuration for Flutter Web
cors_origins = [
    origin.strip()
    for origin in os.getenv(
        "CORS_ALLOWED_ORIGINS",
        "http://localhost:3000,http://127.0.0.1:3000",
    ).split(",")
    if origin.strip()
]

app.add_middleware(
    CORSMiddleware,
    allow_origins=cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/api/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "awaazmap"}


@app.get("/api/health/details")
def health_details() -> dict:
    return {"status": "ok", "service": "awaazmap",
            "graph_loaded": getattr(app.state, "graph_ready", False),
            "coverage": getattr(getattr(app.state, "graph_store", None), "mode", "none"),
            "pilot": {"latitude": config.PILOT_LATITUDE, "longitude": config.PILOT_LONGITUDE,
                      "radius_m": config.PILOT_RADIUS_M}}
