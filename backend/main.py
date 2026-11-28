from fastapi import FastAPI

from config import APP_NAME
from routes import contacts, emergency, journeys, voice

app = FastAPI(title=APP_NAME)

for module in (contacts, emergency, journeys, voice):
    app.include_router(module.router, prefix="/api")


@app.get("/api/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "awaazmap"}
