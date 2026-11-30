# AwaazMap

Voice-first accessible navigation and emergency assistance for India.

**Navigate independently. Never navigate alone.**

Phase 1 provides the Flutter application shell and one shared FastAPI service. See [Member 2 setup](docs/member2_setup.md), the [API contract](docs/api_contract.md), [architecture](docs/architecture.md), and [integration status](docs/integration_status.md).

## Run the backend with Docker
```
docker compose up --build                      # http://localhost:8000  (API docs at /docs)
API_PORT=8010 docker compose up -d             # another host port
docker compose --profile test run --rm tests   # run the backend tests in the container
docker compose --profile test run --rm mobile-tests   # Flutter tests in a container
docker compose --profile build run --rm apk           # builds ./build/awaazmap.apk (set API_BASE_URL to your server)
docker compose down                            # stop; add -v to also delete the database volume
```
The first start needs no internet: the routing graph and reference data ship in `backend/data/` and load into a fresh SQLite database (`backend/scripts/bootstrap.py`). Set `SEED_DEMO_USER=0` in `docker-compose.yml` for an empty user table. From a phone on the same network use `http://<your-computer-ip>:8000`.

## Mumbai city data
The app covers Greater Mumbai and nearby using an OpenStreetMap extract. The generated data (15 MB of walking tiles, a 30 MB elevation download, the transport network and about 35,000 places, facilities and stops in the database) is not committed. Build it once:
```
cd backend && .venv/bin/python scripts/build_mumbai.py      # downloads a 27 MB extract and builds in about 20 seconds
# in Docker (tiles are stored in backend/data/mumbai on your computer):
docker compose run --rm api python scripts/build_mumbai.py
```
Without it the app falls back to the small Bandra pilot. Most Mumbai stops have no accessibility tag in OpenStreetMap, so many show "unknown".

## Run the backend locally
```
cd backend && python -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/bootstrap.py && .venv/bin/uvicorn main:app --reload
.venv/bin/python -m pytest tests
```

## Data honesty
`backend/data/raw/infrastructure_survey.csv` currently contains **dummy** rows (`source=demo_sample`). They are never reported as verified. Replace them with the real field survey, run `backend/scripts/import_survey.py`, then `backend/scripts/export_seed.py`. Map data (c) OpenStreetMap contributors, ODbL.

