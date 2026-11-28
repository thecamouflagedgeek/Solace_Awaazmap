from typing import Protocol

from schemas.voice import VoiceRequest, VoiceResponse


class IntentService(Protocol):
    async def interpret(self, request: VoiceRequest) -> VoiceResponse: ...
