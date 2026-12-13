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
# User (customer / seller) related schema
# ======================================

class User(BaseModel):
    name: NonEmptyStr
    mobile: MobileNumber
    email: EmailStr
    is_active: bool = True


class CustomerSignUpInput(User):
    password: NonEmptyStr


class SellerSignUpInput(User):
    profile_pic: str
    password: str


class UserLoginInput(BaseModel):
    mobile: MobileNumber
    password: str


class CustomerOutput(User):
    customer_id: UUID
    created_at: datetime
    is_active: bool = True


class SellerOutput(User):
    seller_id: UUID
    created_at: datetime
    is_active: bool = True


# ======================================
# Store related schema
# ======================================


class Store(BaseModel):
    name: NonEmptyStr
    store_type: Literal["POS_SYNCED", "KIRANA_BILL"]
    open_time: time = time(8, 0)
    close_time: time = time(23, 0)
    location: str | None = (
        None  # this validation has to be updated (currently it is a placeholder)
    )
    address: NonEmptyStr


class StoreCreate(Store):
    pass


class StoreOutput(Store):
    is_active: bool = True
    is_open: bool = True
    seller_id: UUID
    store_id: UUID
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
