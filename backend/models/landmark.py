from sqlalchemy import Column, Integer, String, Float, JSON
from database import Base


class Landmark(Base):
    __tablename__ = "landmarks"
    id = Column(Integer, primary_key=True)
    landmark_id = Column(String, unique=True, index=True)
    name = Column(String, nullable=False)
    aliases = Column(JSON, default=list)
    category = Column(String)
    latitude = Column(Float, nullable=False)
    longitude = Column(Float, nullable=False)
    accessibility_status = Column(String, default="unknown")
    source = Column(String, default="osm")
