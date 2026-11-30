# AwaazMap technical handoff

AwaazMap is a voice-first accessible navigation prototype for India. Flutter runs on Android and Web with English, Hindi, and Marathi UI. FastAPI serves one shared API under `/api`. SQLAlchemy and SQLite store accounts, consent, contacts, and GIS reference data. The app keeps provider keys on the backend.

## Modules and how they work

| Module | Main code and behaviour |
|---|---|
| Accounts and Medical ID | `backend/routes/auth.py`, `account_profiles.py`, and `contacts.py` handle registration, onboarding, profile edits, and emergency contacts. Passwords use Argon2id. JWTs are backed by revocable sessions. Medical ID is self-reported, and share previews include only consented fields. |
| Walking navigation | `backend/routes/navigation.py` and `services/routing_service.py` calculate OSM routes from the bundled graph using step-free, wheelchair, and slope requirements. Flutter previews the route and shortest alternative, then uses GPS for progress, turns, ETA, and off-route replanning. Routing covers the Bandra West pilot. |
| Nearby Facilities | `GET /api/facilities/live-nearby` queries OpenStreetMap through Overpass from the configured pilot coordinates or an opted-in device location. Results are sorted by straight-line distance. Category and step-free filters use OSM tags, and cards link to their map listings. |
| Regional voice and Awaaz AI | `backend/routes/voice.py` uses Sarvam Saaras v4 for transcription, Bulbul v3 for speech, and local rules for voice commands. `POST /api/assistant/chat` uses Groq GPT-OSS 20B with web search and recent chat context. Completed transcriptions submit automatically. Replies are filtered to letters, digits, and whitespace, with source links shown separately. Read-aloud uses Sarvam only after consent. |
| SOS | Run siren plays a local siren and opens the rescue packet with saved emergency contacts first. The 112 action opens the Android dialer with the number entered. |
| Public transport | Station discovery and the multimodal planner use the Mumbai OSM snapshot and locally built OSM walking tiles when present. The results screen saves origin and destination pairs per account on this device. Timings links to operator schedules. |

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

## Live journey sharing

Use a publicly reachable HTTPS API host for caregiver links. The traveller selects saved contacts and uses the native sharing sheet to deliver the link and status messages. The expiring link is a bearer credential, so anyone it is forwarded to can view the journey until it ends. Keep tracking paths out of reverse-proxy access logs. Uvicorn suppresses these paths in its own access log.

The Journeys page shows route geometry, current GPS, ETA and remaining distance; lets the traveller manage shared contacts, check in, call a trusted contact, open Medical ID, request help and end sharing; and displays recent journey shares. Owner-only APIs return history, update contact selections and rotate a link after a signed-in restore.

The caregiver dashboard polls every eight seconds. Navigation publishes foreground GPS fixes and displays safety check-ins for extended stops or repeated deviations. Safety status updates do not initiate emergency dispatch. SOS can reveal only fields enabled by both the trip-level Medical ID switch and the account's current Medical ID permissions. Arrival confirmation revokes the link and prompts the traveller to share an arrival message. The map is loaded only when a caregiver chooses to enable it.
