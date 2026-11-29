import importlib
import json

from sqlalchemy import create_engine, event
from sqlalchemy.orm import DeclarativeBase, sessionmaker

from config import BACKEND_ROOT, DATABASE_URL


class Base(DeclarativeBase):
    pass


(BACKEND_ROOT / "storage").mkdir(exist_ok=True)

_connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, connect_args=_connect_args,
                       json_serializer=lambda value: json.dumps(value, ensure_ascii=False))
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


def _migrate_reference_tables():
    """Add columns and indexes introduced after the first release (create_all never alters tables)."""
    from sqlalchemy import inspect, text
    with engine.begin() as conn:
        insp = inspect(conn)
        if insp.has_table("transport_stops"):
            cols = {c["name"] for c in insp.get_columns("transport_stops")}
            if "mode" not in cols:
                conn.execute(text("ALTER TABLE transport_stops ADD COLUMN mode VARCHAR DEFAULT 'bus'"))
            if "tags" not in cols:
                conn.execute(text("ALTER TABLE transport_stops ADD COLUMN tags JSON"))
        for table, column in (("landmarks", "latitude"), ("landmarks", "name"), ("facilities", "latitude"),
                              ("transport_stops", "latitude"), ("transport_stops", "mode")):
            if insp.has_table(table):
                conn.execute(text(f"CREATE INDEX IF NOT EXISTS ix_{table}_{column} ON {table} ({column})"))


def init_db():
    """Import every model module so it registers on Base, then create missing tables."""
    from migrations import ensure_account_schema

    ensure_account_schema()
    for m in ("user", "medical_profile", "infrastructure", "landmark", "facility", "transport",
              "emergency_contact", "journey", "emergency"):
        importlib.import_module(f"models.{m}")
    Base.metadata.create_all(bind=engine)
    _migrate_reference_tables()
