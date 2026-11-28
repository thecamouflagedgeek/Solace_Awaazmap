import os
from pathlib import Path

from dotenv import load_dotenv

BACKEND_ROOT = Path(__file__).resolve().parent
load_dotenv(BACKEND_ROOT.parent / ".env")

APP_NAME = os.getenv("APP_NAME", "AwaazMap")
DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./storage/awaazmap.db")
if DATABASE_URL.startswith("sqlite:///./"):
    relative_path = DATABASE_URL.removeprefix('sqlite:///./')
    DATABASE_URL = f"sqlite:///{(BACKEND_ROOT / relative_path).as_posix()}"
EMERGENCY_TEST_MODE = os.getenv("EMERGENCY_TEST_MODE", "true").lower() != "false"
JOURNEY_SHARE_EXPIRY_MINUTES = int(os.getenv("JOURNEY_SHARE_EXPIRY_MINUTES", "60"))

