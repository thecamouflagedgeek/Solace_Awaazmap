import os
from pathlib import Path

from dotenv import load_dotenv

BACKEND_ROOT = Path(__file__).resolve().parent
BASE_DIR = BACKEND_ROOT  # alias used by the GIS code
load_dotenv(BACKEND_ROOT.parent / ".env")

APP_NAME = os.getenv("APP_NAME", "AwaazMap")
DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./storage/awaazmap.db")
if DATABASE_URL.startswith("sqlite:///./"):
    relative_path = DATABASE_URL.removeprefix('sqlite:///./')
    DATABASE_URL = f"sqlite:///{(BACKEND_ROOT / relative_path).as_posix()}"
EMERGENCY_TEST_MODE = os.getenv("EMERGENCY_TEST_MODE", "true").lower() != "false"
JOURNEY_SHARE_EXPIRY_MINUTES = int(os.getenv("JOURNEY_SHARE_EXPIRY_MINUTES", "60"))

# ---- Member 1: GIS / routing -------------------------------------------------
PILOT_LATITUDE = float(os.getenv("PILOT_LATITUDE", "19.0544"))   # Bandra West station
PILOT_LONGITUDE = float(os.getenv("PILOT_LONGITUDE", "72.8406"))
PILOT_RADIUS_M = int(os.getenv("PILOT_RADIUS_M", "700"))

RAW_DIR = BACKEND_ROOT / "data" / "raw"
PROCESSED_DIR = BACKEND_ROOT / "data" / "processed"
RAW_GRAPH = RAW_DIR / "osm_network.graphml"
ACCESSIBLE_GRAPH = PROCESSED_DIR / "accessible_network.graphml"
SURVEY_CSV = RAW_DIR / "infrastructure_survey.csv"

# Routing weights for C(e,u) = ALPHA*D + BETA*B + GAMMA*E + DELTA*U
WEIGHTS = {"alpha": 1.0, "beta": 1.0, "gamma": 1.0, "delta": 1.0}

# Hard-constraint thresholds
MIN_WHEELCHAIR_WIDTH_CM = 90
DEFAULT_MAX_SLOPE_PERCENT = 8.33   # 1:12 ramp guideline
WALK_SPEED_MPS = {"default": 1.2, "wheelchair": 0.9, "limited_walking": 0.7}
