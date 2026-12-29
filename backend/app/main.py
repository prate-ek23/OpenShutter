from contextlib import asynccontextmanager
from typing import Annotated

from fastapi import FastAPI

from .db import close_db_pool, init_db_pool
from .dependencies import DbDep
from .routers import users, admin, auth, customers, sellers, stores


@asynccontextmanager
async def lifespan(app: FastAPI):
    await init_db_pool()
    yield
    await close_db_pool()


app = FastAPI(lifespan=lifespan)

app.include_router(users.router, prefix="/api/v1/users")
app.include_router(admin.router, prefix="/api/v1/admin")
app.include_router(auth.router, prefix="/api/v1/auth")
app.include_router(stores.router, prefix="/api/v1/stores")
# app.include_router(customers.router, prefix="/api/v1/customers")
# app.include_router(sellers.router, prefix="/api/v1/sellers")


@app.get("/health/db")
async def db_health(conn: DbDep):
    result = await conn.fetchval("SELECT 1")
    return {"db": "connected", "result": result}
