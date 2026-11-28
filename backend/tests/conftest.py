import os
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

# Tests use a fresh temporary database filled from data/seed, so they never touch real data
# and behave the same locally and in Docker.
os.environ["DATABASE_URL"] = f"sqlite:///{Path(tempfile.mkdtemp()) / 'test.db'}"
os.environ["SEED_DEMO_USER"] = "0"

from scripts import bootstrap  # noqa: E402

bootstrap.main()
