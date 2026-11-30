# AwaazMap API contract

All API paths use /api. Supply and receive JSON unless the tracking page requests HTML. The server generates authoritative Member 2 schemas in /docs. Authentication is a future integration. Use fictional data with this development service.

| Method and path | Owner | Input → output | Phase 1 |
|---|---|---|---|
| GET /health | Member 1 | — → status `ok`, service `awaazmap` | Shared foundation |
| GET /health/details | Member 1 | — → adds `graph_loaded` and the pilot area | Implemented (Member 1) |
| POST /profiles | Member 1 | User profile → profile with ID | Implemented (Member 1) |
| GET /profiles/{id} | Member 1 | Profile ID → user profile | Implemented (Member 1) |
| PUT /profiles/{id} | Member 1 | User profile → saved profile | Implemented (Member 1) |
| GET /infrastructure | Member 1 | GIS query parameters and infrastructure response pending | Implemented (Member 1) |
| GET /landmarks/search | Member 1 | Search query → landmarks with IDs, names, and locations | Implemented (Member 1) |
| POST /navigation/route | Member 1 | Navigation request → route model | Implemented (Member 1) |
| GET /facilities/nearby | Member 1 | Coordinates and optional category → facilities | Implemented (Member 1) |
| POST /transport/route | Member 1 | Origin and destination → transport legs | Implemented (Member 1) |
| GET /destinations/resolve | Member 1 | Spoken destination text, current position → candidate places | Implemented (Member 1) |
| POST /contacts | Member 2 | user_id, name, phone → same fields plus id | 501 |
| GET /contacts/{user_id} | Member 2 | User ID → contacts array | 501 |
| POST /voice/interpret | Member 2 | transcript, language → intent and optional destination | 501 |
| POST /emergency/sos | Member 2 | user_id and optional location → incident | Simulation |
| GET /emergency/{id} | Member 2 | Incident ID → incident | Simulation |
| GET /emergency/{id}/rescue-packet | Shared | Incident ID → rescue packet | 501 |
| POST /journeys/start | Member 2 | Authenticated destination, owned contact IDs and explicit sharing consent → journey and expiring tracking token | Implemented |
| GET /journeys/active | Member 2 | Restore owner controls for the current active journey | Implemented |
| GET /journeys/history | Member 2 | Recent owner-only journey shares | Implemented |
| POST /journeys/{id}/location | Member 2 | Authenticated latest GPS fix and optional progress, ETA and barrier status | Implemented |
| PUT /journeys/{id}/contacts | Member 2 | Update saved contacts for an active share | Implemented |
| POST /journeys/{id}/link | Member 2 | Rotate a temporary caregiver link after authenticated restore | Implemented |
| POST /journeys/{id}/check-in | Member 2 | Record a traveller-confirmed safety check-in | Implemented |
| POST /journeys/{id}/alert | Member 2 | Authenticated assistance, late or SOS update for the caregiver dashboard | Implemented |
| GET /journeys/share/{token} | Member 2 | Live bearer link → latest location and journey status | Implemented |
| POST /journeys/{id}/end | Member 2 | Owner-only revocation and latest-location deletion | Implemented |
| GET /journeys/track/{token} | Member 2 | Bearer link → mobile-friendly tracking dashboard | Implemented |

- A location uses numeric latitude and longitude, plus optional accuracy_m. GeoJSON LineString positions use [longitude, latitude]. Flutter LatLng takes latitude then longitude.
- A navigation request contains user_id, source, destination, language and confirmed requirements including step_free, wheelchair_accessible and avoid_steep_slopes. The response carries route_id, distance_m, estimated_duration_min, accessibility_status, stairs_present, ramps_available, unknown_segments, geometry, and instructions with instruction, distance_m and optional landmark. Accessibility values are verified_for_profile, inaccessible and unknown. Missing or unrecognised accessibility status maps to unknown. Missing infrastructure values remain null.
- User profiles carry optional id, name, language, disability_category, mobility_aid, explicitly confirmed requirements, optional medical conditions, allergies and medications, emergency contacts, medical sharing consent, and journey sharing consent. Medical diagnoses and user-confirmed functional requirements are independent.
- Voice intents are navigate, route_query, find_facility, find_transport, repeat_instruction, share_journey, emergency_sos, stop_navigation and unknown. Language tags are en-IN, hi-IN and mr-IN.
- An incident includes id, user_id, created_at, optional location, test_mode and notification_status. Status values are pending, sent, delivered, failed and simulated. The rescue packet includes incident_id, location, nearest_landmark, barriers, accessible_entrances and consent-authorised medical_summary. Nullable barriers and entrances represent unavailable data.
- A journey adds id, current_location, active or ended status, updated_at, optional share_token and optional share_expires_at to the start request. Timestamps use ISO 8601 UTC. Shared responses omit owner identity and share credentials. Future ended, expired and revoked links should become inaccessible.
- Invalid Member 2 input returns 422 with FastAPI validation details. Unknown simulated incident IDs return 404. Deferred operations return 501 with a detail message. Member 1 endpoint formats beyond the supplied navigation example are proposals subject to review.

## Phase 2A authenticated account endpoints

`POST /api/auth/register` and `POST /api/auth/login` return `access_token` and `user`. Registration uses full_name, email, phone, password, date_of_birth, optional gender, city and preferred_language. Login uses identifier and password. Dates use YYYY-MM-DD, phones use + followed by the country code and digits, and language values are en, hi and mr.

Send the bearer token for `GET /api/auth/me`, `POST /api/auth/logout`, GET and PUT on `/api/profiles/me`, `/api/profiles/me/medical`, `/api/profiles/me/accessibility`, and `/api/consent/me`. Save resumable onboarding with `POST /api/profiles/me/onboarding/progress/{step}` and finish with `POST /api/profiles/me/onboarding/complete`.

Contacts support `GET /api/contacts/me`, `POST /api/contacts`, and PUT or DELETE on `/api/contacts/{id}`. Send contact_name, relationship, phone_number and is_primary on writes. Legacy contact listing requires authentication and matching ownership.

`GET /api/medical-id/me` aggregates own identity, medical and accessibility data, contacts and consent. `POST /api/medical-id/share-preview` returns the account name, self_reported marker and only the currently authorized and populated fields. It returns 403 when there is nothing authorized to disclose. Protected requests return 401 for invalid, expired or revoked sessions. Owner-scoped contact lookups return 404 for other accounts. Account responses are marked no-store.

## Member 1 endpoint details

Formats follow the Flutter models in `mobile/lib/models`. Extra fields are additive and can be ignored.

- **Profiles** (`/profiles`): body and response use `name`, `language`, `disability_category`, `mobility_aid`, `requirements` (`step_free`, `wheelchair_accessible`, `avoid_steep_slopes`, optionally `max_slope_percent` and `min_pathway_width_cm`), `medical` (`conditions`, `allergies`, `medications`, `sharing_consent`), `contacts` (stored verbatim; the contacts endpoints remain Member 2's) and `journey_sharing_consent`. PUT replaces the whole profile. `mobility_aid` is case-insensitive; `wheelchair` implies step-free routing. Only user-confirmed requirements drive routing, never diagnoses.
- **Navigation** (`POST /navigation/route`): request as above. Response adds `comparison.shortest` (the plain shortest route with its geometry, for before/after display), `snapped` (metres the start and end moved onto the walkable network), `verified_segments`, `total_segments` and `requirements_applied`. `accessibility_status` is always one of `verified_for_profile`, `inaccessible`, `unknown`. The finer level is in `accessibility_detail`: `verified_for_profile` (no unknowns, at least half surveyed), `no_known_barriers`, `partially_verified`, `unverified`. A route is `verified_for_profile` only with real field survey rows. Rows marked `demo_sample` never count. No route returns **404** with a message saying whether a stairs-only route exists or the point is outside the pilot area. Instruction text is English; localisation is done by the app's speech layer.
- **Landmarks** (`GET /landmarks/search?q=`): `results` (also under `landmarks`), each with `id`, `name`, `aliases`, `category`, `location`, plus flat `latitude`/`longitude` and `score`. Matches names and en/hi/mr aliases.
- **Facilities** (`GET /facilities/nearby?lat&lon&category&user_id&radius_m&limit`): `results` (also under `facilities`), each with string `id`, `name`, `category`, `location`, `distance_m`, `accessibility_status` (contract values; OSM `yes` maps to `verified_for_profile`, `no` to `inaccessible`, everything else `unknown`) and the raw tag in `accessibility_detail`. Categories: `hospital`, `pharmacy`, `toilets`, `resting_point`, `entrance`, `lift`. With a `user_id` needing step-free access, places known to be inaccessible are dropped.
- **Destinations** (`GET /destinations/resolve?q&lat&lon&user_id&limit`): for the `navigate` voice intent. Returns `interpreted_category`, `candidates` (name, type, latitude, longitude, distance_m, accessibility_status) and `needs_confirmation`. Reads category words in en/hi/mr from `backend/data/aliases.json` (draft; needs native-speaker review).
- **Transport** (`POST /transport/route`): `legs` where each leg has `mode`, `from`, `to`, `accessible` (true, false or null for unknown) plus richer fields; `limitations[]` to read aloud when boarding accessibility or timetables are unknown; `fully_verified`.
- **Rescue packet helper**: `services.rescue_geo.rescue_geo_context(graph, landmarks, facilities, lat, lon)` returns `nearest_landmark`, `nearby_barriers`, `nearby_accessible_access`, `nearest_hospital` and a `data_note`. Member 2's rescue-packet route can call it with `app.state.graph`; map it onto `barriers` and `accessible_entrances`.

## City-wide update (Mumbai)

- **Coverage:** walking routes and search cover Greater Mumbai and nearby (OSM extract, see `data_sources.md`). `/api/health/details` reports `coverage: "tiles"` (city) or `"legacy"` (Bandra fallback).
- **Route errors** (404, `detail.code`): `origin_outside_coverage`, `destination_outside_coverage`, `too_far` (more than about 14 km on foot), plus the existing `accessibility_constraints` / `unreachable` / `routing_not_ready`.
- `GET /landmarks/search` and `GET /destinations/resolve` accept the user's `lat`/`lon` and rank by distance; unrelated text returns no candidates.
- `GET /destinations/resolve` understands transport words (`station`, `metro`, `bus stop`, `monorail`, `ferry`) and uses extra words as a name filter ("Dadar station" finds the stop named Dadar). Candidates for stops carry `stop_id` and `mode`.
- `GET /transport/stops?lat&lon&mode=train|metro|monorail|bus|ferry&limit&radius_m`: each stop has `mode`, `accessibility_status` (OSM wheelchair tag mapped to yes/limited/no/unknown) and `distance_m`.
- `GET /transport/stops/{stop_id}/accessibility`: `stop.mode`; feature `type` now also includes `shelter`, `information_display`, `audio_announcements`, `tactile_map`. A lift that is mapped counts as `available` unless tagged wheelchair=no. Only features within 150 m of the stop count toward `summary.step_free`. If the caller's `from_lat/from_lon` is outside the map or too far, the station is still returned with `access_route_error`.
- `GET /infrastructure` takes `lat`, `lon`, `radius_m` (default Bandra, 600 m).
- `POST /transport/route` prefers a train, metro or monorail station within 2 km of each end, otherwise the nearest stop; the transit leg has `transit_mode`.

## Public transport and slope updates

- `POST /api/transit/journeys` (same body as `/navigation/route`): `{"journeys": [...], "limitations": [...], "requirements_applied": {...}}`.
  Each journey has `id` (`best`, `fastest`, `no_train`, `no_bus`, `fewest_changes`), `minutes`, `changes`, `walk_m`, `relaxed_access`,
  `accessibility` (`level`, `step_free_requested`, `issues[]` with `code` limited|unknown|not_accessible, `roles` board|alight|change, `station`, `stop_id`),
  `legs[]` and a combined `geometry`. A **walk** leg has `role` access|transfer|egress, `distance_m`, `minutes`, `stairs_present`, `instructions`, `geometry`
  (`error` and `estimated` when no walking route exists). A **ride** leg has `mode`, `line`, `ref`, `operator`, `towards`, `from`, `to`, `stops`, `intermediate`,
  `minutes`, `wait_minutes`. Stations carry `level` (reported|limited|unknown|not_accessible), `features` and `stop_id` (use it with `/transport/stops/{id}/accessibility`).
  For step-free users stations tagged not accessible are not used to board, alight or change unless nothing else exists (`relaxed_access: true`).
  There are **no timetables**: times are estimates (`limitations` contains `no_timetable`, `times_estimated`).
  Errors: `404 no_transit_route`, `503 transit_not_ready`.
- Walking routes now also return `max_slope_percent`, `max_slope_source` (`survey` | `osm` | `dem`; `dem` means estimated from elevation data),
  `steep_m` (metres at 6% or more), `rough_surface_m`, and the same for the shortest route under `comparison.shortest`.
