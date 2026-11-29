from datetime import date
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field, StringConstraints, field_validator

Phone = Annotated[str, Field(pattern=r"^\+[1-9]\d{7,14}$")]
Short = Annotated[str, Field(min_length=1, max_length=120)]
Notes = Annotated[str, Field(max_length=4000)]
Language = Literal["en", "hi", "mr"]
Blood = Literal["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"]
Disability = Literal["mobility", "visual", "hearing", "neurological", "chronic", "temporary", "other", "undisclosed"]
MobilityAid = Literal["manual_wheelchair", "electric_wheelchair", "stick", "walker", "crutches", "prosthetic", "none", "other"]
Requirement = Literal["step_free", "wheelchair_accessible", "avoid_stairs", "avoid_steep_slopes", "avoid_uneven_surfaces", "lift_required", "resting_points", "audio_navigation", "visual_navigation", "boarding_assistance"]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class ProfileInput(Input):
    full_name: Short
    email: EmailStr
    phone: Phone
    date_of_birth: date
    gender: Short | None = None
    city: Short
    preferred_language: Language = "en"

    @field_validator("date_of_birth")
    @classmethod
    def valid_birth_date(cls, value):
        if not date(1900, 1, 1) <= value <= date.today():
            raise ValueError("Invalid birth date")
        return value


class Register(ProfileInput):
    password: Annotated[str, StringConstraints(strip_whitespace=False)]

    @field_validator("password")
    @classmethod
    def strong_password(cls, value):
        if not 12 <= len(value) <= 128 or not any(c.isalpha() for c in value) or not any(c.isdigit() for c in value):
            raise ValueError("Use 12–128 characters with a letter and a number")
        return value


class Login(Input):
    identifier: Annotated[str, Field(min_length=1, max_length=254)]
    password: Annotated[str, StringConstraints(strip_whitespace=False, min_length=1, max_length=128)]


class Condition(Input):
    condition_name: Short
    notes: Notes = ""


class Medication(Input):
    medication_name: Short
    dosage: Notes = ""
    frequency: Notes = ""
    notes: Notes = ""


class Allergy(Input):
    allergen: Short
    reaction: Notes = ""
    notes: Notes = ""


class Medical(Input):
    blood_group: Blood | None = None
    medical_history: Notes = ""
    previous_surgeries: Notes = ""
    emergency_instructions: Notes = ""
    additional_notes: Notes = ""
    conditions: list[Condition] = Field(default_factory=list, max_length=50)
    medications: list[Medication] = Field(default_factory=list, max_length=50)
    allergies: list[Allergy] = Field(default_factory=list, max_length=50)


class Accessibility(Input):
    disability_categories: list[Disability] = Field(default_factory=list, max_length=8)
    mobility_aids: list[MobilityAid] = Field(default_factory=list, max_length=8)
    functional_requirements: list[Requirement] = Field(default_factory=list, max_length=10)
    additional_requirements: Notes = ""


class Contact(Input):
    contact_name: Short
    relationship: Short
    phone_number: Phone
    is_primary: bool = False


class Consent(Input):
    blood_group: bool = False
    conditions: bool = False
    medical_history: bool = False
    medications: bool = False
    allergies: bool = False
    accessibility_requirements: bool = False
    emergency_contacts: bool = False
    # Voice processing consent is kept separate from medical-sharing consent.
    # It controls whether the account may send audio to external STT/TTS providers.
    voice_processing: bool = False


class LanguagePreference(Input):
    preferred_language: Language
