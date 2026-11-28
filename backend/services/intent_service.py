import re
import unicodedata

from schemas.voice import Intent, VoiceResponse


def _contains(text, phrases):
    return any(re.search(r"(?<!\w)" + re.escape(phrase) + r"(?!\w)", text)
               if phrase.isascii() else phrase in text for phrase in phrases)


FACILITIES = {
    "hospital": ("hospital", "hospitals", "aspatal", "अस्पताल", "रुग्णालय"),
    "pharmacy": ("pharmacy", "medical store", "chemist", "दवा की दुकान", "औषध"),
    "washroom": ("washroom", "toilet", "शौचालय", "स्वच्छतागृह"),
    "rest": ("rest area", "rest stop", "विश्रांती"),
}
REQUIREMENTS = {
    "wheelchair_accessible": ("wheelchair", "व्हीलचेयर", "व्हीलचेअर"),
    "step_free": ("step free", "बिना सीढ़ियों", "पायऱ्यांशिवाय"),
    "avoid_stairs": ("avoid stairs", "no stairs", "सीढ़ियों से बच", "पायऱ्या टाळ"),
    "avoid_steep_slopes": ("avoid steep", "तीव्र उतार टाळ"),
}


def _destination(original):
    patterns = (
        r"(?:navigate to|take me to|go to|route to)\s+(.+)",
        r"^(?:(?:mujhe|मुझे|मला)\s+)?(.+?)\s+(?:le chalo|jana hai|jaana hai|ले चलो|जाना है|ला घेऊन चला|इथे जायचे आहे)[.?!।]*$",
    )
    for pattern in patterns:
        match = re.search(pattern, original, re.I)
        if match:
            return match[1].strip(" .?!।") or None
    return None


def interpret(transcript: str) -> VoiceResponse:
    original = unicodedata.normalize("NFKC", transcript).strip()
    text = " ".join(re.sub(r"[.,!?।-]", " ", original.lower()).split())
    def has(*phrases):
        return _contains(text, phrases)

    facilities = [key for key, terms in FACILITIES.items() if _contains(text, terms)]
    requirements = [key for key, terms in REQUIREMENTS.items() if _contains(text, terms)]
    emergency = has("sos", "emergency help", "emergency madad", "आपातकालीन मदद",
                    "आपत्कालीन मदत", "ambulance", "एम्बुलेंस", "रुग्णवाहिका",
                    "इमरजेंसी हेल्प", "इमर्जन्सी मदत")
    if emergency:
        if has("don't", "do not", "not an emergency", "cancel", "nahi", "nako", "नहीं", "नको", "मत", "what is", "meaning"):
            return VoiceResponse(intent=Intent.UNKNOWN, clarification="command")
        return VoiceResponse(intent=Intent.EMERGENCY_SOS)
    if has("medical id", "मेडिकल आईडी", "वैद्यकीय ओळखपत्र"):
        return VoiceResponse(intent=Intent.MEDICAL_ID)
    if has("repeat", "repeat instruction", "phir se", "dobara", "दोहराओ", "पुन्हा", "फिर से"):
        return VoiceResponse(intent=Intent.REPEAT_INSTRUCTION)
    if len(facilities) > 1:
        return VoiceResponse(intent=Intent.UNKNOWN, clarification="facility")
    if facilities:
        return VoiceResponse(intent=Intent.FIND_FACILITY, facility_category=facilities[0],
                             requirements=requirements)
    destination = _destination(original)
    asks_lift = has("lift", "elevator", "लिफ्ट")
    if has("station", "metro", "platform", "स्टेशन", "स्थानक", "फलाट") and (not destination or asks_lift):
        return VoiceResponse(intent=Intent.FIND_TRANSPORT, facility_category="station",
                             requirements=requirements, accessibility_feature="lift"
                             if asks_lift else None)
    if destination or requirements or has("navigate", "route", "take me", "go to", "dikhao", "रास्ता", "मार्ग", "नेविगेट"):
        return VoiceResponse(intent=Intent.NAVIGATE, destination=destination,
                             requirements=requirements, clarification=None if destination else "destination")
    return VoiceResponse(intent=Intent.UNKNOWN, clarification="command")
