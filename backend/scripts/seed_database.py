"""Seed ONE FICTIONAL demo user (wheelchair user, Hindi). No real medical data."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from database import SessionLocal, init_db
from models.user import User
from models.medical_profile import MedicalProfile


def main():
    init_db()
    db = SessionLocal()
    if db.query(User).filter_by(name="Demo User (fictional)").first():
        print("Demo user already exists")
        return
    u = User(name="Demo User (fictional)", preferred_language="hi-IN")
    db.add(u)
    db.flush()
    db.add(MedicalProfile(user_id=u.id, mobility_aid="wheelchair",
                          functional_constraints={"step_free": True, "wheelchair_accessible": True,
                                                  "avoid_steep_slopes": True, "max_slope_percent": 8,
                                                  "min_pathway_width_cm": 90},
                          medical_details={"conditions": [], "allergies": ["penicillin (fictional)"], "medications": []},
                          consent_medical_sharing=True, consent_journey_tracking=True,
                          extras={"disability_category": "locomotor (fictional)", "contacts": []}))
    db.commit()
    print("Seeded demo user id", u.id)


if __name__ == "__main__":
    main()
