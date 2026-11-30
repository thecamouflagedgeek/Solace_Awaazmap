<div align="center">
  <img src="mobile/assets/images/logo.png" alt="AwaazMap logo" width="150" />
  <h1>AwaazMap</h1>
  <p><strong>Voice-first accessible navigation and safety support for India</strong></p>
  <p><em>Navigate independently. Never navigate alone.</em></p>
</div>

---

## The idea

Getting somewhere is harder when a route depends on stairs, an unknown station lift, a missing ramp, or instructions that are difficult to use while moving. AwaazMap brings accessible route planning, nearby facilities, public transport information, voice assistance, a Medical ID, emergency actions, and journey sharing into one Flutter application.

The project is designed around a simple principle: **show what the data says, make uncertainty visible, and let the traveller stay in control.** A route or facility is not described as accessible just because a tag is missing.

## What makes it useful

- **Voice-first assistance:** Speak or type to Awaaz AI. Groq Whisper is the primary cloud speech recognizer; Sarvam is available as a speech fallback. Voice consent is managed in the app settings. Provider keys remain on the backend.
- **Multilingual interaction:** English, Hindi, Marathi, and code-mixed input are supported across the voice workflow. Deterministic command interpretation connects common requests to existing app pages and actions.
- **Accessibility-aware directions:** Walking routes use OSM network data and the traveller's confirmed requirements. Step-free, wheelchair, surface, width, and slope constraints affect route selection when the data supports them.
- **Map-based exploration:** OSM map tiles, route geometry, facilities, landmarks, and transit stops are presented in the app. Map data is credited to OpenStreetMap contributors.
- **Nearby facilities and transit:** Find facilities and stops around a location, inspect mapped accessibility features, and plan transit alternatives. Unknown and estimated data is labelled.
- **Medical ID and consent:** Users manage their profile, accessibility preferences, medical details, emergency contacts, and sharing consent. Medical information is self-reported and only consent-authorised fields are included in a share preview.
- **Emergency actions:** The SOS workflow can play the local siren, show the user's emergency information, and open the phone dialler for 112. The app does not silently place a call or claim that emergency services have been dispatched.
- **Journey sharing:** A traveller can share an expiring journey link, send check-ins and manage a journey from the app. Ending the journey revokes its live link.
- **Android and web:** The same Flutter codebase supports Android and Flutter Web. The web Docker image is served by Nginx and proxies API calls to FastAPI.

## Architecture

```mermaid
flowchart LR
  subgraph Client[Flutter client]
    Android[Android app]
    Web[Flutter Web]
    UI[Accessible screens and map UI]
    State[Providers and Dart services]
    Device[GPS, compass, microphone, Flutter TTS, phone dialler]
    Android --> UI
    Web --> UI
    UI --> State
    State <--> Device
  end

  subgraph Containers[Docker Compose]
    Nginx[Nginx web container]
    API[FastAPI service]
    DB[(SQLite database volume)]
    Nginx -->|static Flutter app| Web
    Nginx -->|/api proxy| API
    API <--> DB
  end

  State -->|HTTPS or HTTP JSON API| Nginx
  State -->|native direct API URL| API

  subgraph Data[Open and local data]
    OSM[OpenStreetMap tiles and features]
    Graph[Accessible walking graph and transit snapshot]
    Survey[Infrastructure survey overlay]
  end
  API --> Graph
  API --> Survey
  UI --> OSM

  subgraph Voice[Backend voice providers]
    Groq[Groq Whisper STT and Awaaz AI]
    Sarvam[Sarvam STT/TTS fallback]
  end
  API --> Groq
  API -. consented fallback .-> Sarvam
```

### How a typical request works

1. The traveller chooses a destination or speaks a request. The app requests microphone and location access only when the feature needs them.
2. For voice input, audio is sent to the backend only after voice consent. The API calls Groq Whisper first and can fall back to Sarvam when configured. Raw audio is processed in memory and transcripts are not logged by the voice service.
3. A voice command is interpreted and connected to the relevant existing workflow, such as destination search, nearby facilities, transport, Medical ID, or SOS. General questions go to the Awaaz AI assistant.
4. Navigation and discovery use the FastAPI endpoints and local GIS/database data. The Flutter map renders returned route geometry and OSM map tiles; it does not use a static screenshot as a route.
5. Spoken responses use Flutter/device TTS where available. Sarvam speech synthesis is a consented fallback.

## Technology

| Layer | Technology | Responsibility |
|---|---|---|
| Mobile and web UI | Flutter, Dart, Provider | Screens, accessibility controls, state, maps, audio and device integrations |
| Maps | `flutter_map`, OpenStreetMap, GeoJSON/LatLng | Map tiles, route lines, locations and facility markers |
| API | Python, FastAPI, Pydantic | Authentication, voice, routing, transit, facilities, journeys and SOS endpoints |
| Persistence | SQLAlchemy, SQLite | Accounts, profiles, contacts, consent, journeys and reference data |
| GIS | OSMnx, NetworkX, GeoPandas, Shapely | OpenStreetMap network processing, accessible routing and spatial search |
| Speech and AI | Groq Whisper, Groq chat, optional Sarvam | Multilingual transcription, assistant responses and cloud voice fallback |
| Containers | Docker Compose, Nginx | Backend, Flutter Web, local database persistence and same-origin API proxy |

## Run with Docker (recommended)

### Requirements

- Docker Desktop with Docker Compose v2, running on Windows, macOS, or Linux.
- Internet access on the first build to download the base images and package dependencies.

### Windows PowerShell

From the repository root:

```powershell
# Create a local env file only if you do not already have one.
if (-not (Test-Path .env)) { Copy-Item .env.example .env }

# Start the API and Flutter Web containers and wait for health checks.
docker compose up --build -d --wait
docker compose ps

# Confirm the API and web server respond.
Invoke-RestMethod http://localhost:8000/api/health
Invoke-WebRequest http://localhost:3000/
```

Open:

- App: [http://localhost:3000](http://localhost:3000)
- API health: [http://localhost:8000/api/health](http://localhost:8000/api/health)
- Interactive API docs: [http://localhost:8000/docs](http://localhost:8000/docs)

The Docker web app uses the current browser origin and Nginx forwards `/api` to the API container. To open it from another device on the same network, use `http://<computer-LAN-IP>:3000` and allow inbound ports 3000 and 8000 through the computer firewall. Browser microphone and location APIs may require HTTPS when accessed over a LAN address; use the native Android app for device testing or configure HTTPS for a deployed web instance.

Useful commands:

```powershell
docker compose logs -f api web  # follow startup and request logs
docker compose restart api      # restart only the API
docker compose down             # stop the stack; keep the database volume
docker compose down -v          # stop and DELETE the persistent database volume
```

SQLite data persists in the `awaaz_storage` named volume. The first-run API bootstrap creates the schema and loads bundled pilot reference data. The Compose health check waits for `/api/health` before starting the web container.

### Environment and keys

The root `.env` file is read by Compose for configuration. Keep real keys in that file or backend environment only; never put them into Flutter source, `--dart-define`, or the web image. `.env.example` is a safe template. Set `GROQ_API_KEY` for Groq voice/chat and `SARVAM_API_KEY` for Sarvam fallback. Authentication requires a `JWT_SECRET` at least 32 characters long. Compose has a development-only fallback so a clean local start can boot; replace it with a random secret before exposing the service to other networks. Do not use the development default in production.

Some useful values:

| Variable | Purpose | Local example |
|---|---|---|
| `API_PORT` | Host port for FastAPI | `8000` |
| `WEB_PORT` | Host port for Flutter Web | `3000` |
| `JWT_SECRET` | Signs revocable authentication tokens | Random, at least 32 characters |
| `GROQ_API_KEY` | Whisper transcription and Awaaz AI responses | Backend-only secret |
| `SARVAM_API_KEY` | STT/TTS fallback provider | Backend-only secret |
| `API_BASE_URL` | Native Android build's API address | Emulator: `http://10.0.2.2:8000`; phone: computer's LAN IP |
| `SEED_DEMO_USER` | Include the fictional demo profile in a fresh database | `1` for demo, `0` for clean data |

### Docker tests and Android APK

```powershell
docker compose --profile test run --rm tests
docker compose --profile test run --rm mobile-tests

# Android emulator build (10.0.2.2 reaches the host from the emulator)
docker compose --profile build run --rm apk
# Output: .\build\awaazmap.apk
```

For a physical Android phone, set `API_BASE_URL` in `.env` to the computer's current LAN address, such as `http://192.168.11.6:8000`, before building the APK. Docker Compose runs the backend and browser client; the native APK is installed separately on the phone.

## Run locally with PowerShell

### 1. Start the backend

Open PowerShell at the repository root:

```powershell
cd .\backend
py -3.12 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
python scripts\bootstrap.py
python -m uvicorn main:app --host 0.0.0.0 --port 8000
```

If PowerShell blocks activation, allow it only for the current shell:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
.\.venv\Scripts\Activate.ps1
```

Keep this terminal open. The API binds to `0.0.0.0` so a physical phone can reach the host when using Wi-Fi or ADB reverse.

### 2. Start Flutter Web in Chrome

In a second PowerShell window:

```powershell
cd .\mobile
flutter pub get
flutter run -d chrome --web-hostname=localhost --web-port=3000 `
  --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

The backend's default CORS origins include `localhost:3000` and `127.0.0.1:3000`. If you change the web origin, add it to `CORS_ALLOWED_ORIGINS` in the root `.env` and restart the backend.

### 3. Run on an Android phone over USB

Enable Developer options and USB debugging on the phone, connect the cable, and accept the phone's RSA authorization prompt. With the backend still running, use another PowerShell window:

```powershell
cd .\mobile
$adb = "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe"
& $adb devices -l
& $adb reverse tcp:8000 tcp:8000
& $adb reverse --list
flutter run -d <device-serial> --dart-define=ADB_REVERSE=true
```

Replace `<device-serial>` with the ID printed by `adb devices -l`. ADB reverse forwards the phone's `127.0.0.1:8000` to the computer over USB; it does not require Wi-Fi. If the cable reconnects, run the reverse command again.

### Optional: Android over Wi-Fi

Connect the phone and computer to the same trusted network, use the computer's current IPv4 address, and run:

```powershell
flutter run -d <device-serial> `
  --dart-define=API_BASE_URL=http://<computer-LAN-IP>:8000
```

Do not configure `0.0.0.0` as the app's server address. It is the backend bind address; clients must use `localhost`, the computer's LAN IP, or ADB reverse.

## How the application is organized

### Flutter client

- `mobile/lib/screens/` contains the Home, navigation, route preview, transport, nearby facilities, Medical ID, assistant, SOS, journeys, settings, onboarding, and account screens.
- `mobile/lib/providers/` coordinates authentication, profile, navigation, journey, emergency, and voice state.
- `mobile/lib/services/` contains API, authentication, voice, navigation, maps, and journey integrations.
- `mobile/lib/models/` defines typed data exchanged with the backend.
- `mobile/assets/` contains the AwaazMap logo, map style, reference images, fonts, and local alert audio.

### FastAPI backend

- `backend/main.py` assembles the API, initializes the database and loads GIS/transit services.
- `backend/routes/` maps REST endpoints to account, voice, navigation, facilities, transit, journey, and SOS features.
- `backend/services/` holds routing, place search, transit planning, voice, journey, and emergency business logic.
- `backend/models/` and `backend/schemas/` define persistence and API contracts.
- `backend/data/seed/` contains the bundled pilot facilities, landmarks, infrastructure, and transit snapshot.
- `backend/storage/` is the local SQLite location. Docker mounts this path to the persistent `awaaz_storage` volume.

Every API route uses the `/api` prefix. `GET /api/health` is the container health probe; `GET /api/health/details` reports GIS coverage state.

## Data, accessibility, and trust

- **OpenStreetMap:** Basemap tiles and mapped features come from OpenStreetMap. OSM data is © OpenStreetMap contributors and is available under the ODbL. Attribute the map in the app and follow the [OSM copyright guidelines](https://www.openstreetmap.org/copyright).
- **Accessibility values:** A tag marked yes/no can be useful evidence, but missing tags remain unknown. Route and station summaries distinguish known information from unknown segments.
- **Field survey:** `backend/data/raw/infrastructure_survey.csv` includes demonstration sample rows. Demo rows must not be represented as verified field survey data.
- **Transit times:** The bundled transit snapshot describes mapped routes and stops, not a live timetable. Journey times are estimates, and real-time arrivals require a current operator feed.
- **Coverage:** Bundled data supports the Bandra pilot. City-wide walking tiles and elevation data are generated datasets and are not part of a clean checkout. The service falls back to pilot coverage when those tiles are absent. Most OSM stations do not have complete lift/ramp data.
- **Medical data:** Medical entries and accessibility preferences are user supplied. SQLite is not encrypted at rest. Use fictional data in demos and restrict access to the database and host.
- **Voice privacy:** External transcription and assistant calls require the saved voice-consent setting. Raw voice is not retained by the backend voice service; do not send sensitive medical or identifying information unless the user explicitly chooses to share it.
- **Emergency scope:** The app can open the 112 dialler and play a local siren. It is not a public-safety dispatch service and does not guarantee that a contact or authority received an alert.

## Current limits to explain in a demo

1. **Unknown accessibility is not a guarantee.** OSM and survey coverage varies. The app preserves that uncertainty rather than inferring ramps or lifts.
2. **No operator live transit feed is bundled.** Transit routes are based on mapped data; durations are estimates, not live arrival predictions.
3. **Mumbai-wide routing is optional data.** For full coverage, build the Mumbai tiles and elevation assets. The checked-in data is a smaller Bandra pilot.
4. **External voice services need credentials and consent.** Without keys, device speech or the configured provider fallback may be available, but cloud transcription/chat is not guaranteed.
5. **Emergency actions are user initiated.** 112 opens the dialler for the traveller to confirm the call. Siren playback is local; automated dispatch is not included.
6. **LAN browser permissions:** Microphone and GPS access on a phone browser generally require HTTPS. Localhost is suitable for desktop development; use the Android client or HTTPS for phone-browser testing.

## Quality checks

Run from the repository root or the relevant project directory:

```powershell
# Backend tests (local Python environment)
cd .\backend
.\.venv\Scripts\python.exe -m pytest tests -q

# Flutter checks
cd ..\mobile
flutter analyze
flutter test
```

Docker equivalents are listed in [Docker tests and Android APK](#docker-tests-and-android-apk). Do not interpret a configured endpoint, a test simulation, or demo dataset as evidence of a live external service.

## Data and project references

- [API contract](docs/api_contract.md)
- [Architecture and integration notes](docs/architecture.md)
- [Current integration status](docs/integration_status.md)
- [Data sources and coverage](docs/data_sources.md)
- [Member 2 local setup](docs/member2_setup.md)
- [Flutter client setup](mobile/README.md)

## For judges and reviewers

The strongest end-to-end walkthrough is: launch the app, set a profile and accessibility preferences, search for an accessible destination, inspect the route and its uncertainty, try a voice command with consent enabled, inspect a nearby facility or transit stop, then review a Medical ID share preview or run the user-controlled SOS workflow. Use demo/fictitious identity data. Explain that the route-quality experience improves as verified survey and live operator datasets are added.

When reviewing the code, start at `mobile/lib/app.dart` and `mobile/lib/config/app_routes.dart`, then follow an existing screen into its provider and service, and finally to the matching `backend/routes/` and `backend/services/` module. FastAPI's live route catalogue is available at `/docs` while the backend is running.
