from sqlalchemy import Column, Integer, String, JSON, Boolean, ForeignKey
from database import Base


class MedicalProfile(Base):
    __tablename__ = "medical_profiles"
    id = Column(Integer, primary_key=True)
    user_id = Column(Integer, ForeignKey("users.id"), unique=True, nullable=False)
    mobility_aid = Column(String, default="none")            # none | wheelchair | walking_aid | other
    functional_constraints = Column(JSON, default=dict)      # user-confirmed, e.g. {"cannot_use_stairs": true}
    medical_details = Column(JSON, default=dict)             # optional: allergies, medications
    consent_medical_sharing = Column(Boolean, default=False)
    consent_journey_tracking = Column(Boolean, default=False)
    extras = Column(JSON, default=dict)                      # disability_category, contacts (verbatim)
