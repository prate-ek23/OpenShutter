from uuid import UUID

from fastapi import APIRouter, Depends
from ..schemas import UserOutput
from ..dependencies import DbDep, require_roles

router = APIRouter(
    # dependencies=[Depends(require_roles("ADMIN"))],
    tags=["Admin"]
)


# get all users, allow only to ADMIN
@router.get("/users", response_model=list[UserOutput])
async def get_all_users(conn: DbDep):

    query = """SELECT user_id, name, email, mobile, created_at, profile_pic, is_active FROM users ORDER BY created_at DESC"""
    rows = await conn.fetch(query)
    # print("rows", rows)

    return [dict(row) for row in rows]


# GET user
@router.get("/users/{id}")
async def get_user(id: UUID, conn: DbDep):

    query = """SELECT email, name, mobile FROM users WHERE user_id=$1"""
    rows = await conn.fetch(query, id)

    return [dict(row) for row in rows]


# update user role to admin


# delete user (for ADMIN)
