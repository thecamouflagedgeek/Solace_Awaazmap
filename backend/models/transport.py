from sqlalchemy import JSON, Column, Float, Integer, String
from database import Base


class TransportStop(Base):
    __tablename__ = "transport_stops"
    id = Column(Integer, primary_key=True)
    stop_id = Column(String, unique=True, index=True)
    name = Column(String)
    latitude = Column(Float, nullable=False)
    longitude = Column(Float, nullable=False)
    accessibility_status = Column(String, default="unknown")
    source = Column(String, default="gtfs")
    mode = Column(String, default="bus", index=True)   # train | metro | monorail | bus | ferry | tram
    tags = Column(JSON, default=dict)                  # OSM accessibility tags (wheelchair, tactile_paving, ...)
