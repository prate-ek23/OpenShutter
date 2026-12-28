from uuid import UUID

import asyncpg
from fastapi import APIRouter, HTTPException, status

from ..schemas import UserMeOutput, UserUpdateInput, UserUpdateOutput
from ..dependencies import CurrentUserDep, DbDep

router = APIRouter(tags=["Users"])


# get one user, allow to ADMIN, and user, but admin can see any other user also, and user can only see himself
# for user - {name, mobile,profile pic}
# for admin -  {all fields except password}


@router.get("/me", response_model=UserMeOutput)
async def get_user(conn: DbDep, current_user: CurrentUserDep):

    query = """
            SELECT name, mobile, email
            FROM users
            WHERE user_id = $1
            """
    row = await conn.fetchrow(query, current_user.user_id)

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="User not found",
        )

    return dict(row)


# delete user (for user) — soft delete and cascade deactivation to seller's stores
@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_me(conn: DbDep, current_user: CurrentUserDep):
    async with conn.transaction():
        row = await conn.fetchrow(
            "UPDATE users SET is_active = FALSE WHERE user_id = $1 RETURNING user_id",
            current_user.user_id,
        )
        if row is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found",
            )

        await conn.execute(
            """
            UPDATE stores
            SET is_active = FALSE, is_open = FALSE, updated_at = NOW()
            WHERE seller_id = $1
            """,
            current_user.user_id,
        )


# change password


# change email / name
# in future - add verification for email before adding or changing
@router.patch("/me/update", response_model=UserUpdateOutput)
async def update_user(conn: DbDep, current_user: CurrentUserDep, data: UserUpdateInput):
    query = """
            UPDATE users
            SET
            name = COALESCE($1, name), email = COALESCE($2, email)
            WHERE user_id = $3
            RETURNING
            name, mobile, email
            """
    try:
        row = await conn.fetchrow(query, data.name, data.email, current_user.user_id)
    except asyncpg.UniqueViolationError:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Email already in use",
        )

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )

    return dict(row)
