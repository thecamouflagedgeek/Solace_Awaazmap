from services.voice_service import VoiceService


class BhashiniVoiceService(VoiceService):
    async def transcribe(self, audio: bytes, language: str) -> str:
        raise NotImplementedError("BHASHINI credentials and pipeline verification pending")

    async def synthesize(self, text: str, language: str) -> bytes:
        raise NotImplementedError("BHASHINI credentials and pipeline verification pending")
