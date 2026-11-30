# Flutter toolchain for tests and Android builds: docker compose --profile test|build run --rm ...
FROM ghcr.io/cirruslabs/flutter:stable AS base
# The base image lags behind; pin the exact Flutter version the app was built with.
RUN cd "$FLUTTER_ROOT" && git fetch --tags -q && git checkout -q 3.47.7 && flutter --version
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
RUN flutter pub get && flutter gen-l10n

# Browser app. API_BASE_URL is intentionally empty so the browser uses its own
# origin; nginx forwards /api requests to the API container.
FROM base AS web-build
RUN flutter build web --release --dart-define=API_BASE_URL=

FROM nginx:alpine AS web
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=web-build /app/build/web /usr/share/nginx/html
EXPOSE 80
