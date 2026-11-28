from sqlalchemy import inspect, text

from database import Base, engine
from models.account import AuthSession, ConsentAudit, MedicalProfile, User
from models.emergency_contact import EmergencyContact


def ensure_account_schema():
    with engine.begin() as connection:
        tables = [model.__table__ for model in (
            User, MedicalProfile, ConsentAudit, AuthSession, EmergencyContact
        )]
        legacy_contacts = inspect(connection).has_table("emergency_contacts")
        new_users = not inspect(connection).has_table("users")
        Base.metadata.create_all(connection, tables=tables)
        if legacy_contacts and new_users:
            # Existing contact owners predate this account system. Reserve their IDs.
            connection.execute(text(
                "INSERT INTO sqlite_sequence(name, seq) "
                "SELECT 'users', COALESCE(MAX(user_id), 0) FROM emergency_contacts"
            ))
        users = {item['name'] for item in inspect(connection).get_columns('users')}
        if 'onboarding_step' not in users:
            connection.execute(text('ALTER TABLE users ADD COLUMN onboarding_step INTEGER NOT NULL DEFAULT 0'))
        columns = {item["name"] for item in inspect(connection).get_columns("emergency_contacts")}
        for name, definition in {
            "relationship": "VARCHAR NOT NULL DEFAULT ''",
            "is_primary": "BOOLEAN NOT NULL DEFAULT 0",
            "created_at": "DATETIME",
        }.items():
            if name not in columns:
                connection.execute(text(f"ALTER TABLE emergency_contacts ADD COLUMN {name} {definition}"))
        connection.execute(text("UPDATE emergency_contacts SET created_at = CURRENT_TIMESTAMP WHERE created_at IS NULL"))
        for index in EmergencyContact.__table__.indexes:
            index.create(connection, checkfirst=True)

