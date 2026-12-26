from uuid import UUID

from fastapi import APIRouter, HTTPException, status

from ..schemas import UserOutput
from ..dependencies import DbDep

router = APIRouter(tags=["Users"])


# get one user, allow to ADMIN, and user, but admin can see any other user also, and user can only see himself
# for user - {name, mobile,profile pic}
# for admin -  {all fields except password}


@router.get("/me", response_model=UserOutput)
async def get_user( conn: DbDep):

    query = """SELECT email, name, mobile FROM users where user_id=$1"""
    row = await conn.fetchrow(query, id)

    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, detail="User not found")

    return dict(row)


# delete user (for user)
