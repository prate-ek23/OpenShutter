from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status

from ..dependencies import CurrentUserDep, DbDep, require_roles
from ..schemas import StoreCreate, StoreOutput, StoreUpdate

router = APIRouter(dependencies=[Depends(require_roles("SELLER"))], tags=["Stores"])

_STORE_SELECT_COLUMNS = """
    store_id,
    seller_id,
    name,
    store_type,
    ST_Y(location::geometry) AS lat,
    ST_X(location::geometry) AS lon,
    address,
    open_time,
    close_time,
    is_open,
    created_at,
    updated_at
"""


@router.post("", response_model=StoreOutput, status_code=status.HTTP_201_CREATED)
async def create_store(
    data: StoreCreate, conn: DbDep, current_user: CurrentUserDep
):
    query = f"""
        INSERT INTO stores (
            seller_id, name, store_type, location, address, open_time, close_time
        )
        VALUES (
            $1,
            $2,
            $3,
            ST_SetSRID(ST_MakePoint($4::float8, $5::float8), 4326)::geography,
            $6,
            $7,
            $8
        )
        RETURNING {_STORE_SELECT_COLUMNS}
    """
    row = await conn.fetchrow(
        query,
        current_user.user_id,
        data.name,
        data.store_type,
        data.lon,
        data.lat,
        data.address,
        data.open_time,
        data.close_time,
    )
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to create store",
        )

    return dict(row)


@router.get("", response_model=list[StoreOutput])
async def list_my_stores(conn: DbDep, current_user: CurrentUserDep):
    query = f"""
        SELECT {_STORE_SELECT_COLUMNS}
        FROM stores
        WHERE seller_id = $1 AND is_active = TRUE
        ORDER BY created_at DESC
    """
    rows = await conn.fetch(query, current_user.user_id)
    return [dict(row) for row in rows]


@router.get("/{store_id}", response_model=StoreOutput)
async def get_my_store(store_id: UUID, conn: DbDep, current_user: CurrentUserDep):
    query = f"""
        SELECT {_STORE_SELECT_COLUMNS}
        FROM stores
        WHERE store_id = $1 AND seller_id = $2 AND is_active = TRUE
    """
    row = await conn.fetchrow(query, store_id, current_user.user_id)
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Store not found",
        )
    return dict(row)


@router.patch("/{store_id}", response_model=StoreOutput)
async def update_my_store(
    store_id: UUID, data: StoreUpdate, conn: DbDep, current_user: CurrentUserDep
):
    if (data.lat is None) != (data.lon is None):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Both lat and lon must be provided together",
        )

    query = f"""
        UPDATE stores
        SET
            name = COALESCE($1, name),
            store_type = COALESCE($2, store_type),
            location = CASE
                WHEN $3::float8 IS NOT NULL AND $4::float8 IS NOT NULL
                THEN ST_SetSRID(ST_MakePoint($3::float8, $4::float8), 4326)::geography
                ELSE location
            END,
            address = COALESCE($5, address),
            open_time = COALESCE($6, open_time),
            close_time = COALESCE($7, close_time),
            is_open = COALESCE($8, is_open),
            updated_at = NOW()
        WHERE store_id = $9 AND seller_id = $10 AND is_active = TRUE
        RETURNING {_STORE_SELECT_COLUMNS}
    """
    row = await conn.fetchrow(
        query,
        data.name,
        data.store_type,
        data.lon,
        data.lat,
        data.address,
        data.open_time,
        data.close_time,
        data.is_open,
        store_id,
        current_user.user_id,
    )
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Store not found",
        )
    return dict(row)


@router.delete("/{store_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_my_store(store_id: UUID, conn: DbDep, current_user: CurrentUserDep):
    row = await conn.fetchrow(
        """
        UPDATE stores
        SET is_active = FALSE, is_open = FALSE, updated_at = NOW()
        WHERE store_id = $1 AND seller_id = $2 AND is_active = TRUE
        RETURNING store_id
        """,
        store_id,
        current_user.user_id,
    )
    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Store not found",
        )
