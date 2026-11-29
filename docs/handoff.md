# AwaazMap technical handoff

AwaazMap is a voice-first accessible navigation prototype for India. Flutter runs on Android and Web with English, Hindi, and Marathi UI. FastAPI serves one shared API under `/api`. SQLAlchemy and SQLite store accounts, consent, contacts, and GIS reference data. The app keeps provider keys on the backend.

## Modules and how they work

| Module | Main code and behaviour |
|---|---|
| Accounts and Medical ID | `backend/routes/auth.py`, `account_profiles.py`, and `contacts.py` handle registration, onboarding, profile edits, and emergency contacts. Passwords use Argon2id. JWTs are backed by revocable sessions. Medical ID is self-reported, and share previews include only consented fields. |
| Walking navigation | `backend/routes/navigation.py` and `services/routing_service.py` calculate OSM routes from the bundled graph using step-free, wheelchair, and slope requirements. Flutter previews the route and shortest alternative, then uses GPS for progress, turns, ETA, and off-route replanning. Routing covers the Bandra West pilot. |
| Nearby Facilities | `GET /api/facilities/live-nearby` queries OpenStreetMap through Overpass from the configured pilot coordinates or an opted-in device location. Results are sorted by straight-line distance. Category and step-free filters use OSM tags, and cards link to their map listings. |
| Regional voice and Awaaz AI | `backend/routes/voice.py` uses Sarvam Saaras v4 for transcription, Bulbul v3 for speech, and local rules for voice commands. `POST /api/assistant/chat` uses Groq GPT-OSS 20B with web search and recent chat context. Completed transcriptions submit automatically. Replies are filtered to letters, digits, and whitespace, with source links shown separately. Read-aloud uses Sarvam only after consent. |
| SOS simulation | `POST /api/emergency/sos` creates an in-memory test incident. Flutter plays a bundled eight-second siren after confirmation. Users can stop or replay it, and leaving the screen stops it. Calls and contact notifications are disabled. |
| Transport, journey sharing, rescue | The transport backend can return pilot legs using mapped stops, with accessibility or timetable gaps. The transport screen is still illustrative. Journey-sharing and rescue-packet endpoints return HTTP 501. |

## Run locally on Windows

Use Python 3.12 or later and a Flutter SDK compatible with `mobile/pubspec.yaml`. Create the root `.env` from `.env.example` if it is missing. Set a private `JWT_SECRET`, `SARVAM_API_KEY`, and `GROQ_API_KEY`. Keep `EMERGENCY_TEST_MODE=true` for the prototype. `PILOT_LATITUDE` and `PILOT_LONGITUDE` set the default map location. `OSM_OVERPASS_URL` can override the facility lookup server.

From the repository root, use two PowerShell terminals.

```powershell
Set-Location backend
python -m venv .venv  # First setup only
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m uvicorn main:app --reload --port 8000
```

```powershell
Set-Location mobile
flutter pub get
flutter run -d chrome --web-hostname=localhost --web-port=3000 --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

If `flutter` is missing from PATH, invoke `flutter.bat` from the Flutter SDK’s `bin` directory. For the Android emulator, use `http://10.0.2.2:8000` as the API base URL. The backend loads bundled map reference data on startup. Check `/api/health/details` for graph status and `/docs` for the API. Restart FastAPI after changing `.env`.

## Verification and remaining work

- Run `python -m pytest backend/tests -q` from the root with the backend virtual environment active. From `mobile`, run `flutter analyze` and `flutter test`. Latest recorded run passed 60 backend tests and 17 Flutter tests.
- Smoke-test registration and Medical ID, the Bandra pilot route, nearby facility search, a voice question with a spoken reply, and simulated SOS with Stop and Replay. Live checks returned OSM facilities in Bandra and Pune, a 673 m pilot route, and real Sarvam transcription and reply audio. Physical-device microphone, speaker, and GPS checks remain open for the latest build.
- The infrastructure survey contains demo rows. OSM accessibility tags do not establish live lift or ramp conditions. Broader routing needs more graph and survey data. Production deployment needs HTTPS, protected storage for medical records, and a security review. ABHA is unintegrated.
- The `frontend` branch has uncommitted changes, including new files. Review both tracked and untracked files before committing or transferring the workspace.

See [API contract](api_contract.md), [architecture](architecture.md), and [data sources](data_sources.md) for deeper reference.
