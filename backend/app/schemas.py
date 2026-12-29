from datetime import datetime, time
from typing import Annotated, Literal

from pydantic import BaseModel, EmailStr, Field, SecretStr, StringConstraints
from uuid import UUID

MobileNumber = Annotated[
    str,
    Field(
        min_length=10,
        max_length=10,
        pattern=r"^[0-9]{10}$",
        examples=["9876543210"],
    ),
]

NonEmptyStr = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1),
]

Password = Annotated[SecretStr, Field(min_length=8, max_length=128)]


# ======================================
# Auth related schema
# ======================================
class Token(BaseModel):
    access_token: str
    token_type: str = "bearer"


class AuthUser(BaseModel):
    user_id: UUID
    roles: list[str]


# ======================================
# User (customer / seller) related schema
# ======================================


class User(BaseModel):
    name: NonEmptyStr
    mobile: MobileNumber
    email: EmailStr
    is_active: bool = True


class UserSignUpInput(User):
    password: Password


class CustomerSignUpInput(UserSignUpInput):
    pass


class SellerSignUpInput(UserSignUpInput):
    pass


class UserLoginInput(BaseModel):
    mobile: MobileNumber
    password: Password


# schema for user self-service output (hides internal fields like is_active / created_at)
class UserMeOutput(BaseModel):
    name: NonEmptyStr
    mobile: MobileNumber
    email: EmailStr


# schema for customer / admin output
class UserOutput(User):
    user_id: UUID
    created_at: datetime
    is_active: bool = True


class CustomerOutput(UserOutput):
    pass


class SellerOutput(UserOutput):
    pass


class UserUpdateInput(BaseModel):
    name: NonEmptyStr | None = None
    email: EmailStr | None = None


class UserUpdateOutput(UserUpdateInput):
    mobile: MobileNumber


class AdminUserUpdateInput(BaseModel):
    name: NonEmptyStr | None = None
    email: EmailStr | None = None
    mobile: MobileNumber | None = None
    is_active: bool | None = None


# ======================================
# Store related schema
# ======================================

Latitude = Annotated[float, Field(ge=-90, le=90)]
Longitude = Annotated[float, Field(ge=-180, le=180)]


class StoreBase(BaseModel):
    name: NonEmptyStr
    store_type: Literal["POS_SYNCED", "KIRANA_BILL"]
    lat: Latitude
    lon: Longitude
    address: NonEmptyStr
    open_time: time = time(8, 0)
    close_time: time = time(23, 0)


class StoreCreate(StoreBase):
    pass


class StoreUpdate(BaseModel):
    name: NonEmptyStr | None = None
    store_type: Literal["POS_SYNCED", "KIRANA_BILL"] | None = None
    lat: Latitude | None = None
    lon: Longitude | None = None
    address: NonEmptyStr | None = None
    open_time: time | None = None
    close_time: time | None = None
    is_open: bool | None = None


class StoreOutput(StoreBase):
    store_id: UUID
    seller_id: UUID
    is_open: bool
    created_at: datetime
    updated_at: datetime


# ======================================
# Store inventory Related schema
# ======================================

# ======================================
# Product Related schema
# ======================================

# ======================================
# Shop OCR Correction Related schema
# ======================================

# ======================================
# Shop OCR Correction Related schema
# ======================================
