from sqlalchemy import inspect, text

from database import Base, engine
from models.account import AuthSession, ConsentAudit, MedicalProfile, User
from models.emergency_contact import EmergencyContact


def ensure_account_schema():
    with engine.begin() as connection:
        if connection.dialect.name == "sqlite":
            connection.exec_driver_sql("BEGIN IMMEDIATE")
        tables = [model.__table__ for model in (
            User, MedicalProfile, ConsentAudit, AuthSession, EmergencyContact
        )]
        schema = inspect(connection)
        legacy_contacts = schema.has_table("emergency_contacts")
        new_users = not schema.has_table("account_users")
        if new_users and schema.has_table("users") and any(
            item["name"] == "password_hash" for item in schema.get_columns("users")
        ):
            # Phase 2A databases predate GIS. SQLite preserves their foreign keys
            # and account IDs when the tables move to the account namespace.
            connection.execute(text("ALTER TABLE users RENAME TO account_users"))
            connection.execute(text("ALTER TABLE medical_profiles RENAME TO account_medical_profiles"))
            new_users = False
        Base.metadata.create_all(connection, tables=tables)
        if legacy_contacts and new_users:
            # Existing contact owners predate this account system. Reserve their IDs.
            connection.execute(text(
                "INSERT INTO sqlite_sequence(name, seq) "
                "SELECT 'account_users', COALESCE(MAX(user_id), 0) FROM emergency_contacts"
            ))
        users = {item['name'] for item in inspect(connection).get_columns('account_users')}
        if 'onboarding_step' not in users:
            connection.execute(text('ALTER TABLE account_users ADD COLUMN onboarding_step INTEGER NOT NULL DEFAULT 0'))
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
