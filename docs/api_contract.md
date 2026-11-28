# AwaazMap API contract

All API paths use /api. Supply and receive JSON unless the tracking page requests HTML. The server generates authoritative Member 2 schemas in /docs. Authentication is a future integration. Use fictional data with this development service.

| Method and path | Owner | Input → output | Phase 1 |
|---|---|---|---|
| GET /health | Member 1 | — → status `ok`, service `awaazmap` | Shared foundation |
| POST /profiles | Member 1 | User profile → profile with ID | Proposed |
| GET /profiles/{id} | Member 1 | Profile ID → user profile | Proposed |
| PUT /profiles/{id} | Member 1 | User profile → saved profile | Proposed |
| GET /infrastructure | Member 1 | GIS query parameters and infrastructure response pending | Proposed |
| GET /landmarks/search | Member 1 | Search query → landmarks with IDs, names, and locations | Proposed |
| POST /navigation/route | Member 1 | Navigation request → route model | Proposed |
| GET /facilities/nearby | Member 1 | Coordinates and optional category → facilities | Proposed |
| POST /transport/route | Member 1 | Origin and destination → transport legs | Proposed |
| POST /contacts | Member 2 | user_id, name, phone → same fields plus id | 501 |
| GET /contacts/{user_id} | Member 2 | User ID → contacts array | 501 |
| POST /voice/interpret | Member 2 | transcript, language → intent and optional destination | 501 |
| POST /emergency/sos | Member 2 | user_id and optional location → incident | Simulation |
| GET /emergency/{id} | Member 2 | Incident ID → incident | Simulation |
| GET /emergency/{id}/rescue-packet | Shared | Incident ID → rescue packet | 501 |
| POST /journeys/start | Member 2 | user_id, destination, sharing_consent=true → journey | 501 |
| POST /journeys/{id}/location | Member 2 | Location → updated journey | 501 |
| GET /journeys/share/{token} | Member 2 | Token → destination, current_location, updated_at | 501 |
| POST /journeys/{id}/end | Member 2 | Journey ID → ended journey | 501 |
| GET /journeys/track/{token} | Member 2 | Token → HTML tracking page | 501 HTML |

- A location uses numeric latitude and longitude, plus optional accuracy_m. GeoJSON LineString positions use [longitude, latitude]. Flutter LatLng takes latitude then longitude.
- A navigation request contains user_id, source, destination, language and confirmed requirements including step_free, wheelchair_accessible and avoid_steep_slopes. The response carries route_id, distance_m, estimated_duration_min, accessibility_status, stairs_present, ramps_available, unknown_segments, geometry, and instructions with instruction, distance_m and optional landmark. Accessibility values are verified_for_profile, inaccessible and unknown. Missing or unrecognised accessibility status maps to unknown. Missing infrastructure values remain null.
- User profiles carry optional id, name, language, disability_category, mobility_aid, explicitly confirmed requirements, optional medical conditions, allergies and medications, emergency contacts, medical sharing consent, and journey sharing consent. Medical diagnoses and user-confirmed functional requirements are independent.
- Voice intents are navigate, route_query, find_facility, find_transport, repeat_instruction, share_journey, emergency_sos, stop_navigation and unknown. Language tags are en-IN, hi-IN and mr-IN.
- An incident includes id, user_id, created_at, optional location, test_mode and notification_status. Status values are pending, sent, delivered, failed and simulated. The rescue packet includes incident_id, location, nearest_landmark, barriers, accessible_entrances and consent-authorised medical_summary. Nullable barriers and entrances represent unavailable data.
- A journey adds id, current_location, active or ended status, updated_at, optional share_token and optional share_expires_at to the start request. Timestamps use ISO 8601 UTC. Shared responses omit owner identity and share credentials. Future ended, expired and revoked links should become inaccessible.
- Invalid Member 2 input returns 422 with FastAPI validation details. Unknown simulated incident IDs return 404. Deferred operations return 501 with a detail message. Member 1 endpoint formats beyond the supplied navigation example are proposals subject to review.
