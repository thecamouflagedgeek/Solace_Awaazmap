from sqlalchemy import Column, Integer, String, Float
from database import Base


class Facility(Base):
    __tablename__ = "facilities"
    id = Column(Integer, primary_key=True)
    name = Column(String)
    category = Column(String, index=True)   # hospital | pharmacy | toilets | resting_point | entrance
    latitude = Column(Float, nullable=False)
    longitude = Column(Float, nullable=False)
    accessibility_status = Column(String, default="unknown")   # yes | limited | no | unknown
    source = Column(String, default="osm")
