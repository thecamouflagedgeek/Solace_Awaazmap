from datetime import datetime

from sqlalchemy import ForeignKey, Index, text
from sqlalchemy.orm import Mapped, mapped_column

from database import Base
from models.account import utc_now


class EmergencyContact(Base):
    __tablename__ = "emergency_contacts"
    __table_args__ = (
        Index("uq_contact_user_phone", "user_id", "phone", unique=True),
        Index("uq_contact_user_primary", "user_id", unique=True,
              sqlite_where=text("is_primary = 1")),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("account_users.id"), index=True)
    name: Mapped[str]
    phone: Mapped[str]
    relationship: Mapped[str] = mapped_column(default="")
    is_primary: Mapped[bool] = mapped_column(default=False)
    created_at: Mapped[datetime] = mapped_column(default=utc_now)
