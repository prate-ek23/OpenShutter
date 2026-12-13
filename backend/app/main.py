from contextlib import asynccontextmanager
from typing import Annotated

import asyncpg
from fastapi import Depends, FastAPI

from .db import close_db_pool, get_db, init_db_pool


@asynccontextmanager
async def lifespan(app: FastAPI):
    await init_db_pool()
    yield
    await close_db_pool()


app = FastAPI(lifespan=lifespan)

DbDep = Annotated[asyncpg.Connection, Depends(get_db)]


@app.get("/health/db")
async def db_health(conn: DbDep):
    result = await conn.fetchval("SELECT 1")
    return {"db": "connected", "result": result}
