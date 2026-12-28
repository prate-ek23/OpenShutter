from uuid import UUID

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status
from ..schemas import AdminUserUpdateInput, UserOutput
from ..dependencies import DbDep, require_roles

router = APIRouter(dependencies=[Depends(require_roles("ADMIN"))], tags=["Admin"])


# get all users, allow only to ADMIN
@router.get("/users", response_model=list[UserOutput])
async def get_all_users(conn: DbDep):

    query = """
            SELECT 
            user_id, name, email, mobile, created_at, profile_pic, is_active 
            FROM users 
            ORDER BY created_at 
            DESC
            """
    rows = await conn.fetch(query)
    # print("rows", rows)

    return [dict(row) for row in rows]


# GET user
@router.get("/users/{id}", response_model=UserOutput)
async def get_user(id: UUID, conn: DbDep):

    query = """
            SELECT
            user_id, name, email, mobile, is_active, created_at
            FROM users
            WHERE user_id = $1
            """
    row = await conn.fetchrow(query, id)

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )

    return dict(row)


# update any user, any detail (for ADMIN)
@router.patch("/users/{id}", response_model=UserOutput)
async def update_user(id: UUID, data: AdminUserUpdateInput, conn: DbDep):
    query = """
            UPDATE users
            SET
                name = COALESCE($1, name),
                email = COALESCE($2, email),
                mobile = COALESCE($3, mobile),
                is_active = COALESCE($4, is_active)
            WHERE user_id = $5
            RETURNING user_id, name, email, mobile, is_active, created_at
            """
    try:
        row = await conn.fetchrow(
            query, data.name, data.email, data.mobile, data.is_active, id
        )
    except asyncpg.UniqueViolationError:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="A user with this mobile or email already exists",
        )

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )

    return dict(row)


# update user role to admin


# delete user (for ADMIN) — hard delete
@router.delete("/users/{id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_user(id: UUID, conn: DbDep):
    try:
        row = await conn.fetchrow(
            "DELETE FROM users WHERE user_id = $1 RETURNING user_id",
            id,
        )
    except (asyncpg.ForeignKeyViolationError, asyncpg.RestrictViolationError):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Cannot delete user with existing stores or reservations; deactivate instead",
        )

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )
