from sqlalchemy import Column, Integer, String, Float, Boolean, JSON
from database import Base


class InfrastructureSegment(Base):
    __tablename__ = "infrastructure_segments"
    id = Column(Integer, primary_key=True)
    segment_id = Column(String, unique=True, index=True)
    osm_way_id = Column(String)
    geometry = Column(JSON)                  # GeoJSON LineString
    length_m = Column(Float)
    stairs = Column(String, default="unknown")   # true | false | unknown
    ramp = Column(String, default="unknown")
    ramp_slope_percent = Column(Float)
    width_cm = Column(Float)
    surface = Column(String)
    barriers = Column(JSON, default=dict)    # encroachment, open_drain, waterlogging, lift_status, tactile
    nearest_landmark = Column(String)
    source = Column(String)                  # field_survey | demo_sample | osm
    verified_at = Column(String)
