from datetime import UTC, datetime
from itertools import count
from threading import Lock

from fastapi import HTTPException

from config import EMERGENCY_TEST_MODE
from schemas.emergency import Incident, SOSRequest
from services.notification_service import simulated_status

_ids = count(1)
_incidents: dict[int, Incident] = {}
_lock = Lock()


def simulate(request: SOSRequest) -> Incident:
    if not EMERGENCY_TEST_MODE:
        raise HTTPException(501, "Real emergency dispatch is unavailable")
    with _lock:
        incident = Incident(id=next(_ids), user_id=request.user_id,
                            created_at=datetime.now(UTC),
                            notification_status=simulated_status(), test_mode=True)
        _incidents[incident.id] = incident
        if len(_incidents) > 100:
            del _incidents[next(iter(_incidents))]
    return incident


def get_incident(incident_id: int) -> Incident:
    with _lock:
        incident = _incidents.get(incident_id)
    if incident is None:
        raise HTTPException(404, "Simulated incident not found")
    return incident
