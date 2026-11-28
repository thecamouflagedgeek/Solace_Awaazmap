# Phase 1 architecture

Flutter screens and widgets render Provider state. Providers call device and HTTP services. Dart models define the JSON boundary and preserve unknown accessibility values. The app can open without the API and exposes a retryable connection check. Locale preferences use secure storage. The microphone test is foreground and user-initiated.

The backend registers Member 2 routers on one FastAPI app. SQLAlchemy models share one declarative base, engine, and session factory. Table creation and migrations are deferred until both members settle the shared schema. Simulated incidents are bounded in process memory and omit coordinates. Other Member 2 operations expose validation contracts and return 501. Tracking has an inactive HTML page.

Member 1 should review the new app entry point, configuration, database session, profile data shape, and API prefix before connecting existing GIS work. Rescue packets depend on verified GIS data and consent-authorised access. Journey sharing will require unguessable tokens, expiry, revocation on end, and owner authorization for updates.
