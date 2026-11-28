import importlib

from sqlalchemy import create_engine, event
from sqlalchemy.orm import DeclarativeBase, sessionmaker

from config import BACKEND_ROOT, DATABASE_URL


class Base(DeclarativeBase):
    pass


(BACKEND_ROOT / "storage").mkdir(exist_ok=True)

_connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, connect_args=_connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False)


if engine.dialect.name == "sqlite":
    @event.listens_for(engine, "connect")
    def enable_sqlite_foreign_keys(connection, _):
        connection.execute("PRAGMA foreign_keys=ON")


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def init_db():
    """Import every model module so it registers on Base, then create missing tables."""
    from migrations import ensure_account_schema

    ensure_account_schema()
    for m in ("user", "medical_profile", "infrastructure", "landmark", "facility", "transport",
              "emergency_contact", "journey", "emergency"):
        importlib.import_module(f"models.{m}")
    Base.metadata.create_all(bind=engine)
