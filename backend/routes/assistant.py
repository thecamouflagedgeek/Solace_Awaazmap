from typing import Literal

from fastapi import APIRouter, HTTPException
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field, StringConstraints, field_validator
from typing_extensions import Annotated

from integrations import groq
from services.auth_service import CurrentUser, rate_limit

router = APIRouter(prefix="/assistant", tags=["assistant"])


class Message(BaseModel):
    role: Literal["user", "assistant"]
    content: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=4000)]


class ChatRequest(BaseModel):
    messages: list[Message] = Field(min_length=1, max_length=9)
    language: Literal["en-IN", "hi-IN", "mr-IN"]
    consent: Literal[True]

    @field_validator("consent", mode="before")
    @classmethod
    def explicit_consent(cls, value):
        if value is not True:
            raise ValueError("Explicit consent required")
        return value


@router.post("/chat")
async def chat(request: ChatRequest, user: CurrentUser):
    if (request.messages[-1].role != "user" or
            any(message.role != ("user" if index % 2 == 0 else "assistant")
                for index, message in enumerate(request.messages))):
        raise HTTPException(422, "Invalid conversation sequence")
    rate_limit(f"assistant:{user.id}")
    result = await groq.answer([message.model_dump() for message in request.messages], request.language)
    return JSONResponse(result, headers={"Cache-Control": "no-store"})
