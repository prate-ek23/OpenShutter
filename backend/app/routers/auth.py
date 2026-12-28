from typing import Annotated

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.security import OAuth2PasswordRequestForm

from ..security import create_access_token, hash_password, verify_password

from ..dependencies import DbDep

from ..schemas import CustomerSignUpInput, SellerSignUpInput, Token

router = APIRouter(tags=["Auth"])


# Customer SIGNUP
@router.post("/signup/customer", response_model=Token, status_code=status.HTTP_201_CREATED)
async def signUup_customer(data: CustomerSignUpInput, conn: DbDep):
    hashed = hash_password(data.password.get_secret_value())

    try:
        async with conn.transaction():
            query = """INSERT INTO users (name, mobile, email, password) VALUES ($1, $2, $3, $4) RETURNING user_id,name, mobile, email, is_active, created_at"""
            row = await conn.fetchrow(query, data.name, data.mobile, data.email, hashed)

            if row is None:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="Failed to create user",
                )

            await conn.execute(
                "INSERT INTO customer_profiles (user_id) VALUES ($1)", row["user_id"]
            )

    except asyncpg.UniqueViolationError:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A user with this mobile or email already exists",
        )

    access_token = create_access_token(user_id=row["user_id"], roles=["CUSTOMER"])
    return Token(access_token=access_token)


# Seller SIGNUP
@router.post("/signup/seller", response_model=Token, status_code=status.HTTP_201_CREATED)
async def signUup_seller(data: SellerSignUpInput, conn: DbDep):
    hashed = hash_password(data.password.get_secret_value())

    try:
        async with conn.transaction():
            query = """INSERT INTO users (name, mobile, email, password) VALUES ($1, $2, $3, $4) RETURNING user_id,name, mobile, email, is_active, created_at"""
            row = await conn.fetchrow(query, data.name, data.mobile, data.email, hashed)

            if row is None:
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="Failed to create user",
                )

            await conn.execute(
                "INSERT INTO seller_profiles (user_id) VALUES ($1)", row["user_id"]
            )

    except asyncpg.UniqueViolationError:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A user with this mobile or email already exists",
        )

    access_token = create_access_token(user_id=row["user_id"], roles=["SELLER"])
    return Token(access_token=access_token)


# Login
@router.post("/token", response_model=Token)
async def login_for_access_token(
    form_data: Annotated[OAuth2PasswordRequestForm, Depends()], conn: DbDep
):
    query = """
            SELECT 
            u.user_id, u.password, u.is_active, 
            (cp.user_id IS NOT NULL) AS is_customer, 
            (sp.user_id IS NOT NULL) AS is_seller, 
            (ap.user_id IS NOT NULL) AS is_admin 
            FROM users u 
            LEFT JOIN customer_profiles cp ON cp.user_id = u.user_id 
            LEFT JOIN seller_profiles sp ON sp.user_id = u.user_id 
            LEFT JOIN admin_profiles ap ON ap.user_id = u.user_id 
            WHERE u.mobile = $1
            """
    row = await conn.fetchrow(query, form_data.username)

    if (
        row is None
        or not row["is_active"]
        or not verify_password(form_data.password, row["password"])
    ):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect mobile or password",
            headers={"WWW-Authenticate": "Bearer"},
        )

    roles = [
        role
        for role, flag in (
            ("CUSTOMER", row["is_customer"]),
            ("SELLER", row["is_seller"]),
            ("ADMIN", row["is_admin"]),
        )
        if flag
    ]
    access_token = create_access_token(user_id=row["user_id"], roles=roles)
    return Token(access_token=access_token)
