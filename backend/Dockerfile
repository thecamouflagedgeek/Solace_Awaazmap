FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

# Pinned, reproducible dependencies (generated from the tested virtualenv)
COPY requirements.lock .
RUN pip install -r requirements.lock

COPY . .

# Run as a non-root user; storage/ holds the SQLite database (mounted as a volume)
RUN useradd --create-home --uid 10001 awaaz \
    && mkdir -p /app/storage \
    && chown -R awaaz:awaaz /app
USER awaaz

EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=5s --start-period=40s --retries=5 \
    CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/api/health', timeout=4).status == 200 else 1)"

ENTRYPOINT ["./docker-entrypoint.sh"]
