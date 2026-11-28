import importlib
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

import config
from config import APP_NAME
from database import init_db
from routes import contacts, emergency, journeys, voice
from services import gis_service, routing_service


@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    try:
        app.state.graph = gis_service.load_graph()
        routing_service.get_classified(app.state.graph)
        app.state.graph_ready = True
    except FileNotFoundError:
        app.state.graph = None
        app.state.graph_ready = False
    yield


app = FastAPI(title=APP_NAME, lifespan=lifespan)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

# Member 2 routers declare their own short prefixes; /api is added here.
for module in (contacts, emergency, journeys, voice):
    app.include_router(module.router, prefix="/api")

# Member 1 routers already carry the full /api/... prefix.
for name in ("profiles", "navigation", "landmarks", "destinations", "facilities", "infrastructure", "transport"):
    app.include_router(importlib.import_module(f"routes.{name}").router)


@app.get("/api/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "awaazmap"}


@app.get("/api/health/details")
def health_details() -> dict:
    return {"status": "ok", "service": "awaazmap",
            "graph_loaded": getattr(app.state, "graph_ready", False),
            "pilot": {"latitude": config.PILOT_LATITUDE, "longitude": config.PILOT_LONGITUDE,
                      "radius_m": config.PILOT_RADIUS_M}}
