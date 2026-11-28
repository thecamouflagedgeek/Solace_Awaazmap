from typing import Protocol

from schemas.emergency import RescuePacket


class RescueService(Protocol):
    async def generate(self, incident_id: int) -> RescuePacket: ...
