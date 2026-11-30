# AwaazMap

Voice-first accessible navigation and emergency assistance for India.

**Navigate independently. Never navigate alone.**

Phase 1 provides the Flutter application shell and one shared FastAPI service. See [Member 2 setup](docs/member2_setup.md), the [API contract](docs/api_contract.md), [architecture](docs/architecture.md), and [integration status](docs/integration_status.md).

## Run the complete app with Docker

Docker Compose starts the FastAPI backend and the Flutter web app. The web app is served by Nginx, which forwards `/api` requests to the backend, so it works from the same computer or another device on the LAN without baking a machine-specific API address into Flutter.

```
docker compose up --build -d --wait
docker compose ps
```

Open the app at `http://localhost:3000`, the backend at `http://localhost:8000`, and API docs at `http://localhost:8000/docs`. To use the web app from another device on the same network, open `http://<computer-LAN-IP>:3000`. Allow ports 3000 and 8000 through the computer firewall if needed. The app uses a persistent named volume for SQLite data; `docker compose down` keeps it, while `docker compose down -v` deletes it.

The default JWT signing secret is for local development only. Before exposing the app beyond a trusted development network, copy `.env.example` to `.env` and replace `JWT_SECRET` with a random secret of at least 32 characters. Add `GROQ_API_KEY` and `SARVAM_API_KEY` there if cloud voice features are needed; never put provider keys in Flutter build arguments.

```powershell
docker compose --profile test run --rm tests
docker compose --profile test run --rm mobile-tests
docker compose --profile build run --rm apk   # builds ./build/awaazmap.apk
docker compose down
```

The first start needs no internet for the bundled Bandra pilot routing and reference data; these load into a fresh SQLite database. Mumbai-wide routing tiles and real GTFS data remain optional generated datasets. The APK build profile targets the Android emulator by default (`10.0.2.2:8000`); set `API_BASE_URL` in `.env` to the computer's LAN IP when building for a physical Android phone. The native phone app is installed on the device separately; Docker Compose provides its backend and web client.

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

