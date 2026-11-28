from sqlalchemy.orm import Mapped, mapped_column
from database import Base


class EmergencyContact(Base):
    __tablename__ = "emergency_contacts"
    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(index=True)
    name: Mapped[str]
    phone: Mapped[str]
