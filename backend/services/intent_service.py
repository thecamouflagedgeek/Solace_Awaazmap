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
    "avoid_stairs": ("avoid stairs", "no stairs", "without stairs", "no steps", "सीढ़ियों से बच", "सीढ़ियां न हों", "पायऱ्या टाळ", "पायऱ्या नको"),
    "avoid_steep_slopes": ("avoid steep", "तीव्र उतार टाळ"),
}


def _destination(original):
    patterns = (
        r"(?:navigate to|take me to|go to|route to)\s+(.+)",
        r"(?:i want to go to|i need to go to|want to go to)\s+(.+)",
        r"(?:change (?:my )?destination to|change (?:the )?destination to)\s+(.+)",
        r"(?:change (?:that|it) to)\s+(.+)",
        r"^(?:(?:mujhe|मुझे|मला)\s+)?(.+?)\s+(?:le chalo|jana hai|jaana hai|ले चलो|जाना है|ला घेऊन चला|इथे जायचे आहे)[.?!।]*$",
    )
    for pattern in patterns:
        match = re.search(pattern, original, re.I)
        if match:
            value = re.split(
                r"\s+(?:using|with|without|via|by)\s+(?:a\s+)?(?:wheelchair|step[- ]?free|accessible|no stairs|public transport|metro|bus|train)",
                match[1],
                maxsplit=1,
                flags=re.I,
            )[0]
            return value.strip(" .?!।") or None
    return None


def _origin(original):
    patterns = (
        r"(?:i am|i'm|im|currently)\s+(?:at|in)\s+(.+?)(?:\s+and\s+i\s+(?:want|need)|[,;]|$)",
        r"(?:start(?:ing)? from|from)\s+(.+?)(?:\s+(?:to|and|then)\s+|[,;]|$)",
        r"(?:मैं|मुझे)\s+(.+?)\s+से\s+",
    )
    for pattern in patterns:
        match = re.search(pattern, original, re.I)
        if match:
            return match[1].strip(" .?!।,") or None
    return None


def _route_endpoints(original):
    patterns = (
        r"(?:find|plan|show|give me|calculate)\s+(?:(?:my|a|the)\s+)?(?:accessible\s+)?(?:route|directions)\s+from\s+(.+?)\s+to\s+(.+?)[.?!।]*$",
        r"(?:take me|navigate|travel)\s+from\s+(.+?)\s+to\s+(.+?)[.?!।]*$",
    )
    for pattern in patterns:
        match = re.search(pattern, original, re.I)
        if match:
            origin = match[1].strip(" .?!।,") or None
            destination = match[2].strip(" .?!।,") or None
            if origin and destination:
                return origin, destination
    return None, None


def interpret(transcript: str) -> VoiceResponse:
    original = unicodedata.normalize("NFKC", transcript).strip()
    text = " ".join(re.sub(r"[.,!?।-]", " ", original.lower()).split())
    def has(*phrases):
        return _contains(text, phrases)

    facilities = [key for key, terms in FACILITIES.items() if _contains(text, terms)]
    requirements = [key for key, terms in REQUIREMENTS.items() if _contains(text, terms)]
    route_origin, route_destination = _route_endpoints(original)

    affirmative = text.strip() in {
        "yes", "yeah", "confirm", "start it", "haan", "हाँ", "हां", "हो", "होय", "ठीक है", "ठीक आहे"
    }
    if text.strip() in {"no", "nope", "nah", "nahi", "nako", "नहीं", "नही", "नको", "नाही"}:
        return VoiceResponse(intent=Intent.DECLINE)
    if has("pause navigation", "pause route", "रास्ता रोक", "नेव्हिगेशन थांबवा", "नेविगेशन रोकें", "मार्ग थांबवा"):
        return VoiceResponse(intent=Intent.PAUSE_NAVIGATION)
    if has("resume navigation", "continue navigation", "resume route", "मार्ग सुरू", "नेविगेशन फिर से शुरू", "पुन्हा सुरू"):
        return VoiceResponse(intent=Intent.RESUME_NAVIGATION)
    if has("where am i", "where am i right now", "how far", "distance left", "next turn", "what is my next turn", "how long", "कितनी दूर", "अगला मोड़", "मी कुठे आहे", "किती अंतर"):
        return VoiceResponse(intent=Intent.GET_NAVIGATION_STATUS)
    if has("are there stairs", "stairs ahead", "any barriers", "accessibility barriers", "आगे सीढ़ियां", "पुढे पायऱ्या"):
        return VoiceResponse(intent=Intent.QUERY_ROUTE_ACCESSIBILITY)
    if has("find another accessible route", "alternate route", "दुसरा मार्ग"):
        return VoiceResponse(intent=Intent.CHANGE_ROUTE, requirements=requirements)
    if has("who can see my location", "is my location still being shared", "sharing status", "location being shared", "मेरी लोकेशन शेयर हो रही है", "माझे लोकेशन शेअर होत आहे"):
        return VoiceResponse(intent=Intent.GET_SHARING_STATUS)
    if has("read this page", "read my journey", "read journey details", "tell me the journey details", "read out the page", "read my location", "what is my location", "माझी माहिती वाचा", "मेरी जानकारी पढ़ो"):
        return VoiceResponse(intent=Intent.READ_JOURNEY_DATA)
    if has("safety check in", "safety check-in", "check in", "check-in", "मेरा चेक इन", "सुरक्षा जांच", "सेफ्टी चेक इन"):
        return VoiceResponse(intent=Intent.SEND_CHECK_IN)
    if has("need assistance", "request assistance", "tell my caregiver i need help", "request help", "मदद चाहिए", "मला मदत हवी", "मला मदत पाहिजे"):
        return VoiceResponse(intent=Intent.REQUEST_ASSISTANCE)
    if has("running late", "i am late", "i'm late", "send delay update", "उशीर होत आहे", "मुझे देर हो रही है", "मला उशीर होत आहे"):
        late_contact = re.search(r"tell\s+(.+?)\s+(?:i am|i'm|im)\s+(?:running\s+)?late", original, re.I)
        return VoiceResponse(
            intent=Intent.REPORT_DELAY,
            contact=late_contact[1].strip(" .?!।,") if late_contact else None,
        )
    if has("stop sharing", "stop sharing my location", "stop my location sharing", "stop journey sharing", "end sharing", "location share band", "शेयरिंग बंद", "शेअरिंग थांबवा"):
        return VoiceResponse(intent=Intent.STOP_JOURNEY_SHARING)
    if has("start navigation", "begin navigation", "start directions", "नेविगेशन शुरू", "मार्गदर्शन सुरू करा"):
        return VoiceResponse(intent=Intent.START_NAVIGATION)
    if affirmative:
        return VoiceResponse(intent=Intent.START_NAVIGATION)
    if has("cancel my journey", "cancel navigation", "stop navigation", "end navigation", "नेविगेशन बंद", "मार्गदर्शन बंद करा"):
        return VoiceResponse(intent=Intent.STOP_NAVIGATION)
    if has("i've reached", "i have reached", "reached my destination", "arrived"):
        return VoiceResponse(intent=Intent.STOP_JOURNEY_SHARING)
    call_match = re.search(
        r"(?:call|phone)\s+(?:my\s+)?(.+?)[.!?।]*$",
        original,
        re.I,
    )
    if has("call a contact", "call someone", "call trusted contact", "कॉल लगाओ"):
        return VoiceResponse(intent=Intent.CALL_CONTACT)
    if call_match and not has("emergency", "ambulance", "sos", "आपातकालीन"):
        return VoiceResponse(intent=Intent.CALL_CONTACT, contact=call_match[1].strip(" .?!।,"))
    contact_match = re.search(
        r"(?:share (?:(?:my )?(?:live )?(?:location|journey)|it) with|tell)\s+(.+?)(?:\s+until\s+.+)?[.!?।]*$|(?:मेरी यात्रा|मेरी लोकेशन)\s+(.+?)\s+के साथ साझा|(?:माझी यात्रा|माझे स्थान)\s+(.+?)\s+सोबत शेअर",
        original,
        re.I,
    )
    if contact_match:
        contact = next((value for value in contact_match.groups() if value), "")
        return VoiceResponse(intent=Intent.SHARE_JOURNEY, contact=contact.strip(" .?!।,"))

    emergency = has("sos", "emergency help", "emergency madad", "आपातकालीन मदद",
                    "आपत्कालीन मदत", "ambulance", "एम्बुलेंस", "रुग्णवाहिका",
                    "इमरजेंसी हेल्प", "इमर्जन्सी मदत")
    if emergency:
        if has("don't", "do not", "not an emergency", "cancel", "nahi", "nako", "नहीं", "नको", "मत", "what is", "meaning"):
            return VoiceResponse(intent=Intent.UNKNOWN, clarification="command")
        return VoiceResponse(intent=Intent.EMERGENCY_SOS)
    if has("medical id", "मेडिकल आईडी", "वैद्यकीय ओळखपत्र"):
        return VoiceResponse(intent=Intent.MEDICAL_ID)
    if has("use my current location", "set my starting point", "start from here", "मेरी वर्तमान जगह", "माझ्या सध्याच्या ठिकाणाहून"):
        return VoiceResponse(intent=Intent.SET_ORIGIN)
    if has("repeat", "repeat instruction", "phir se", "dobara", "दोहराओ", "पुन्हा", "फिर से"):
        return VoiceResponse(intent=Intent.REPEAT_INSTRUCTION)
    if route_destination is None and len(facilities) > 1:
        return VoiceResponse(intent=Intent.UNKNOWN, clarification="facility")
    if route_destination is None and facilities:
        return VoiceResponse(intent=Intent.FIND_FACILITY, facility_category=facilities[0],
                             requirements=requirements)
    destination = route_destination or _destination(original)
    asks_lift = has("lift", "elevator", "लिफ्ट")
    if route_destination is None and has("station", "metro", "platform", "स्टेशन", "स्थानक", "फलाट") and (not destination or asks_lift):
        return VoiceResponse(intent=Intent.FIND_TRANSPORT, facility_category="station",
                             requirements=requirements, accessibility_feature="lift"
                             if asks_lift else None)
    if destination is None and requirements and (has("route", "way", "avoid", "without", "no steps", "no stairs", "मार्ग", "रास्ता", "टाळ", "बच")):
        return VoiceResponse(intent=Intent.CHANGE_ROUTE, requirements=requirements)
    if has("cannot use this entrance", "can't use this entrance", "cannot use this entry", "यह प्रवेश द्वार उपयोग नहीं कर सकता", "हा प्रवेश वापरू शकत नाही"):
        return VoiceResponse(intent=Intent.CHANGE_ROUTE, accessibility_feature="entrance_barrier")
    if destination or requirements or has("navigate", "route", "take me", "go to", "dikhao", "रास्ता", "मार्ग", "नेविगेट"):
        transit = has("metro", "local train", "public transport", "bus", "train", "मेट्रो", "बस", "रेल")
        return VoiceResponse(intent=Intent.NAVIGATE, origin=route_origin or _origin(original), destination=destination,
                             transit=transit,
                             requirements=requirements, clarification=None if destination else "destination")
    return VoiceResponse(intent=Intent.UNKNOWN, clarification="command")
