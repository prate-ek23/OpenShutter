from typing import Annotated
from uuid import UUID

import asyncpg
import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer

from .security import decode_access_token
from .schemas import AuthUser

from .db import get_db

DbDep = Annotated[asyncpg.Connection, Depends(get_db)]

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/token")


async def get_current_user(
    token: Annotated[str, Depends(oauth2_scheme)], conn: DbDep
) -> AuthUser:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Could not validate credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )

    try:
        payload = decode_access_token(token)
        sub = payload.get("sub")
        if sub is None:
            raise credentials_exception

        user_id = UUID(sub)

    except (jwt.InvalidTokenError, ValueError):
        raise credentials_exception

    row = await conn.fetchrow(
        """Select u.is_active, (cp.user_id IS NOT NULL) AS is_customer, (sp.user_id IS NOT NULL) AS is_seller, (ap.user_id IS NOT NULL) AS is_admin FROM users u LEFT JOIN customer_profiles cp ON cp.user_id = u.user_id LEFT JOIN seller_profiles sp ON sp.user_id = u.user_id LEFT JOIN admin_profiles ap ON ap.user_id = u.user_id WHERE u.user_id = $1""",
        user_id,
    )
    if row is None or not row["is_active"]:
        raise credentials_exception

    roles = [
        role
        for role, flag in (
            ("CUSTOMER", row["is_customer"]),
            ("ADMIN", row["is_admin"]),
            ("SELLER", row["is_seller"]),
        )
        if flag
    ]

    return AuthUser(user_id=user_id, roles=roles)


CurrentUserDep = Annotated[AuthUser, Depends(get_current_user)]


def require_roles(*allowed_roles: str):
    async def checker(user: CurrentUserDep) -> AuthUser:
        if not set(user.roles).intersection(allowed_roles):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN, detail="Insufficient permissions"
            )
        return user

    return checker

AdminDep = Annotated[AuthUser, Depends(require_roles("ADMIN"))]
SellerDep = Annotated[AuthUser, Depends(require_roles("SELLER"))]
CustomerDep = Annotated[AuthUser, Depends(require_roles("CUSTOMER"))]
