# OpenShutter

**Hyperlocal live-inventory discovery and 15-minute walk-in stock reservations for neighborhood retail.**

OpenShutter bridges physical neighborhood stores—both **POS-synced supermarkets** (`POS_SYNCED`) and **bill-photo kirana shops** (`KIRANA_BILL`)—with nearby customers looking for verified in-stock items. Instead of standard e-commerce delivery, customers discover open stores within a geographic radius, place a concurrency-safe 15-minute hold backed by a 4-digit pickup PIN, and collect in store.

> **Project Status:** Active development (MVP Phase).  
> The **database schema, Auth/RBAC, user/admin CRUD, and seller-owned store CRUD** are implemented today. **Valkey (Redis)** and **Typesense** are provisioned in `docker-compose.yml` and ready to be wired in during upcoming phases.

---

## Table of Contents

- [What Makes OpenShutter Different](#what-makes-openshutter-different)
- [System Architecture](#system-architecture)
- [Flow Diagrams](#flow-diagrams)
- [Database Schema](#database-schema)
- [Implemented API Endpoints](#implemented-api-endpoints)
- [Roadmap & Progress](#roadmap--progress)
- [Future Improvements & Planned Features](#future-improvements--planned-features)
- [Local Development Setup](#local-development-setup)
- [Repository Structure](#repository-structure)

---

## What Makes OpenShutter Different

Rather than modeling a generic clean-inventory e-commerce store, OpenShutter's design accounts for messy real-world retail constraints directly in PostgreSQL:

| Capability | Design | Current State |
| :--- | :--- | :--- |
| **Dual-source inventory + confidence** | Supports both `POS_SYNCED` stores and `KIRANA_BILL` shops with a `confidence_score` (`0.00–1.00`) and `last_restocked_at` timestamp | Schema & seed data ready |
| **Per-shop OCR correction memory** | `shop_ocr_corrections` maps `(store_id, raw_ocr_norm) → product_id` with `hit_count` so repeated billing shorthand (`aml tza 1l ttra`, `magi msl 6pk`) resolves cheaply per shop | Schema & seed data ready |
| **Phonetic + attribute product matching** | `products` combines `ean_barcode`, GIN-indexed `JSONB` `attributes`, and `phonetic_tokens` to reconcile messy queries and OCR text to canonical SKUs | Schema & seed data ready |
| **Concurrency-safe 15-min holds** | Generated `available_qty`, `CHECK (reserved_qty <= total_physical_qty)`, partial unique lock index, partial expiry index, and 4-digit `pickup_pin` | Schema & seed data ready |
| **Hyperlocal unmet-demand logging** | `unmet_search_logs` captures `geohash_prefix`, `requested_qty`, and `max_found_qty` to turn failed searches into localized restocking signals | Schema & seed data ready |
| **Raw `asyncpg` + Postgres-first integrity** | Uses explicit SQL connection pooling, transactions, and DB-level constraints instead of hiding contention logic behind ORM magic | Implemented |

---

## System Architecture

Solid arrows represent components **currently wired and running**. Dashed arrows represent services **already provisioned in Docker or planned** for Phases 2–4 and post-MVP.

```mermaid
flowchart TB
    subgraph Clients["Clients (Planned / API Consumers)"]
        CUST["Customer Client"]
        SELL["Seller Client"]
        ADM["Admin Client"]
    end

    subgraph API["FastAPI Backend (backend/app)"]
        MAIN["FastAPI App & Lifespan Pool"]
        AUTH["Auth & RBAC Layer (JWT + DB Role Lookup)"]

        subgraph ActiveRouters["Implemented Routers"]
            R_AUTH["/api/v1/auth"]
            R_USERS["/api/v1/users"]
            R_ADMIN["/api/v1/admin"]
            R_STORES["/api/v1/stores"]
        end

        subgraph PlannedRouters["Planned / Stub Routers"]
            R_PROD["/api/v1/products & inventory"]
            R_CUST["/api/v1/customers (nearby + reservations)"]
            R_SELL["/api/v1/sellers (fulfill + OCR)"]
        end
    end

    subgraph Infra["Infrastructure (docker-compose.yml)"]
        PG[("PostgreSQL 18 + PostGIS 3.7\n(openshutter_db)")]
        REDIS[("Valkey 8 / Redis\n(openshutter_redis)")]
        TS[("Typesense 30.2\n(openshutter_search)")]
    end

    subgraph Workers["Planned Background Components"]
        EXP["Reservation Expiry Worker\n(15-min TTL Sweep)"]
        OCR["Bill-Photo OCR Pipeline\n(Normalization + Learning Loop)"]
    end

    CUST & SELL & ADM --> MAIN
    MAIN --> AUTH
    AUTH --> R_AUTH & R_USERS & R_ADMIN & R_STORES
    AUTH -.-> R_PROD & R_CUST & R_SELL

    R_AUTH & R_USERS & R_ADMIN & R_STORES -->|"asyncpg pool"| PG
    R_PROD & R_CUST & R_SELL -.-> PG
    R_CUST -.->|"Geo cache / TTL keys"| REDIS
    R_PROD & R_CUST -.->|"Typo-tolerant search"| TS
    EXP -.->|"Scan ACTIVE expired holds"| PG
    EXP -.-> REDIS
    OCR -.->|"Lookup & hit_count upsert"| PG
```

### Tech Stack

| Layer | Technology | Role |
| :--- | :--- | :--- |
| **API** | Python 3.13+, FastAPI, Pydantic v2, `pydantic-settings` | Async REST API, validation, OpenAPI docs |
| **Auth** | `PyJWT` (`HS256`), `bcrypt`, `OAuth2PasswordBearer` | JWT issuing/verification, password hashing, live DB role & `is_active` checks |
| **DB Driver** | `asyncpg` (connection pool `min=2, max=10`) | Raw parameterized SQL, explicit transactions |
| **Primary DB** | PostgreSQL 18 + PostGIS 3.7 + `pgcrypto` | Relational integrity, `GEOGRAPHY(POINT, 4326)` spatial indexing, UUIDs |
| **Cache / TTL** | Valkey 8 (`redis` client in `pyproject.toml`) | Provisioned — planned for query caching & reservation TTL workflows |
| **Search** | Typesense 30.2 (`typesense` client in `pyproject.toml`) | Provisioned — planned for typo-tolerant catalog search |
| **Tooling** | Docker Compose, `uv` | Local multi-service orchestration & dependency management |

---

## Flow Diagrams

### 1. Implemented Flow — Auth, RBAC & Seller Store Lifecycle

```mermaid
sequenceDiagram
    actor User as Seller / Customer / Admin
    participant API as FastAPI Router
    participant Dep as get_current_user & require_roles
    participant DB as PostgreSQL (PostGIS)

    User->>API: POST /api/v1/auth/signup/seller (or /token)
    API->>DB: Transaction: INSERT users + seller_profiles
    DB-->>API: user_id (or 409 UniqueViolation)
    API-->>User: 201 Created {access_token, token_type: "bearer"}

    User->>API: POST /api/v1/stores (Bearer JWT + lat, lon)
    API->>Dep: Decode JWT & verify live user + roles
    Dep->>DB: LEFT JOIN customer/seller/admin_profiles WHERE user_id = $1
    DB-->>Dep: is_active=TRUE, roles=["SELLER"]
    Dep-->>API: AuthUser(user_id, roles)
    API->>DB: INSERT stores with ST_MakePoint(lon, lat)::geography
    DB-->>API: Created store row (ST_Y lat, ST_X lon)
    API-->>User: 201 Created StoreOutput (is_active hidden)

    Note over User,DB: Seller offboarding (DELETE /api/v1/users/me)
    User->>API: DELETE /api/v1/users/me
    API->>DB: Transaction: users.is_active=FALSE + linked stores is_active=FALSE, is_open=FALSE
    DB-->>API: Committed
    API-->>User: 204 No Content
```

### 2. Planned Core Flow — Nearby Discovery, 15-Min Atomic Hold & Fulfillment

```mermaid
sequenceDiagram
    actor Customer
    actor Seller
    participant API as FastAPI Backend
    participant TS as Typesense
    participant DB as PostgreSQL (PostGIS)
    participant Worker as Expiry Worker / Valkey

    Customer->>API: Search item (q, lat, lon, radius_m, qty)
    API->>TS: Typo-tolerant product query
    TS-->>API: Matching canonical product_ids
    API->>DB: Filter active/open stores via ST_DWithin & available_qty >= qty
    alt Zero or insufficient stock nearby
        API->>DB: INSERT unmet_search_logs (geohash_prefix, requested_qty, max_found_qty)
    end
    DB-->>API: Nearby stores ranked by distance & confidence_score
    API-->>Customer: Ranked results

    Customer->>API: POST reservation (store_id, product_id, qty)
    API->>DB: BEGIN -> SELECT store_inventory ... FOR UPDATE
    alt Enough stock & no active duplicate lock
        API->>DB: UPDATE reserved_qty += qty, active_lockers_count += 1
        API->>DB: INSERT stock_reservations (ACTIVE, pickup_pin, expires_at = NOW()+15m)
        API->>DB: COMMIT
        API-->>Customer: 201 Created {reservation_id, pickup_pin, expires_at}
    else Out of stock or duplicate ACTIVE lock
        API->>DB: ROLLBACK
        API-->>Customer: 409 Conflict
    end

    alt Customer picks up within 15 min
        Seller->>API: Fulfill reservation with pickup_pin
        API->>DB: Verify PIN -> status=FULFILLED, decrement physical & reserved qty
        API-->>Seller: 200 OK
    else Hold expires after 15 min
        Worker->>DB: Sweep WHERE status='ACTIVE' AND expires_at < NOW()
        Worker->>DB: status=EXPIRED, decrement reserved_qty & active_lockers_count
    end
```

### 3. Planned Data Loop — Kirana Bill OCR & Per-Shop Correction Memory

```mermaid
flowchart LR
    IMG["Kirana Bill Photo"] --> OCR["OCR Text Extraction\n(raw_ocr_norm)"]
    OCR --> LOOKUP{"Lookup in\nshop_ocr_corrections\n(store_id, raw_ocr_norm)"}
    LOOKUP -->|"Cache Hit"| INC["Increment hit_count &\nResolve product_id"]
    LOOKUP -->|"Miss"| MATCH["Fuzzy / Phonetic Match\nagainst products.phonetic_tokens\n& attributes"]
    MATCH --> CONFIRM["Seller Confirms SKU"]
    CONFIRM --> UPSERT["Upsert into\nshop_ocr_corrections"]
    INC & UPSERT --> INV["Update store_inventory\n(qty, confidence_score,\nlast_restocked_at)"]
```

---

## Database Schema

Generated directly from [db/init.sql](db/init.sql) (PostgreSQL 18 + PostGIS 3.7 + `pgcrypto`).

### Entity-Relationship Diagram

```mermaid
erDiagram
    users ||--o| customer_profiles : "has role"
    users ||--o| seller_profiles : "has role"
    users ||--o| admin_profiles : "has role"

    seller_profiles ||--o{ stores : "owns"
    stores ||--o{ store_inventory : "stocks"
    products ||--o{ store_inventory : "listed in"

    stores ||--o{ stock_reservations : "holds at"
    products ||--o{ stock_reservations : "reserved item"
    customer_profiles ||--o{ stock_reservations : "places hold"

    stores ||--o{ shop_ocr_corrections : "learns shorthand"
    products ||--o{ shop_ocr_corrections : "maps to"

    users {
        UUID user_id PK
        TEXT name
        TEXT mobile UK
        TEXT email UK
        TEXT password
        TEXT profile_pic "nullable"
        BOOLEAN is_active
        TIMESTAMPTZ created_at
    }

    customer_profiles {
        UUID user_id PK,FK "ref users"
    }

    seller_profiles {
        UUID user_id PK,FK "ref users"
    }

    admin_profiles {
        UUID user_id PK,FK "ref users"
    }

    stores {
        UUID store_id PK
        UUID seller_id FK "ref seller_profiles"
        TEXT name
        TEXT store_type "POS_SYNCED | KIRANA_BILL"
        GEOGRAPHY location "POINT 4326"
        TEXT address
        BOOLEAN is_open
        TIME open_time
        TIME close_time
        BOOLEAN is_active
        TIMESTAMPTZ created_at
        TIMESTAMPTZ updated_at
    }

    products {
        UUID product_id PK
        TEXT ean_barcode UK "nullable"
        TEXT canonical_heading
        TEXT title
        TEXT brand
        JSONB attributes
        TEXT phonetic_tokens
        TIMESTAMPTZ created_at
        TIMESTAMPTZ updated_at
    }

    store_inventory {
        UUID store_id PK,FK "ref stores"
        UUID product_id PK,FK "ref products"
        INT total_physical_qty
        INT reserved_qty
        INT active_lockers_count
        INT available_qty "GENERATED STORED"
        NUMERIC confidence_score "0.00 to 1.00"
        TIMESTAMPTZ last_restocked_at
    }

    stock_reservations {
        UUID reservation_id PK
        UUID store_id FK "ref stores"
        UUID product_id FK "ref products"
        UUID user_id FK "ref customer_profiles"
        INT locked_qty
        CHAR_4 pickup_pin
        TEXT status "ACTIVE | FULFILLED | EXPIRED | CANCELLED"
        TIMESTAMPTZ expires_at
        TIMESTAMPTZ created_at
    }

    shop_ocr_corrections {
        UUID store_id PK,FK "ref stores"
        TEXT raw_ocr_norm PK
        UUID product_id FK "ref products"
        INT hit_count
    }

    unmet_search_logs {
        UUID id PK
        TEXT geohash_prefix
        TEXT query_text
        INT requested_qty
        INT max_found_qty
        TEXT session_id
        TIMESTAMPTZ created_at
    }
```

### Schema Reference Tables

<details>
<summary><strong>1. Identity &amp; Role Profile Tables</strong></summary>

| Table | Primary Key | Foreign Keys &amp; Delete Rule | Notable Constraints / Columns |
| :--- | :--- | :--- | :--- |
| `users` | `user_id` (`UUID`) | — | `mobile` `UNIQUE`, `email` `UNIQUE`, `is_active` default `TRUE`, `profile_pic` nullable |
| `customer_profiles` | `user_id` (`UUID`) | `users(user_id)` `ON DELETE CASCADE` | Presence row grants `CUSTOMER` role |
| `seller_profiles` | `user_id` (`UUID`) | `users(user_id)` `ON DELETE CASCADE` | Presence row grants `SELLER` role |
| `admin_profiles` | `user_id` (`UUID`) | `users(user_id)` `ON DELETE CASCADE` | Presence row grants `ADMIN` role |

</details>

<details>
<summary><strong>2. Stores &amp; Canonical Product Catalog</strong></summary>

| Table | Primary Key | Foreign Keys &amp; Delete Rule | Notable Constraints / Columns |
| :--- | :--- | :--- | :--- |
| `stores` | `store_id` (`UUID`) | `seller_id → seller_profiles(user_id)` `ON DELETE RESTRICT` | `store_type IN ('POS_SYNCED', 'KIRANA_BILL')`, `location GEOGRAPHY(POINT, 4326)`, `open_time` (`08:00`), `close_time` (`23:00`), `is_open`, `is_active` |
| `products` | `product_id` (`UUID`) | — | `ean_barcode` `UNIQUE` (nullable), `attributes` `JSONB` (default `'{}'`), `phonetic_tokens` `TEXT` |

</details>

<details>
<summary><strong>3. Live Inventory &amp; 15-Minute Reservations</strong></summary>

| Table | Primary Key | Foreign Keys &amp; Delete Rule | Notable Constraints / Columns |
| :--- | :--- | :--- | :--- |
| `store_inventory` | `(store_id, product_id)` | `stores` `CASCADE`, `products` `CASCADE` | `total_physical_qty >= 0`, `reserved_qty >= 0`, `reserved_qty <= total_physical_qty`, `active_lockers_count >= 0`, `available_qty` **`GENERATED ALWAYS AS (total_physical_qty - reserved_qty) STORED`**, `confidence_score` `NUMERIC(3,2)` (`0..1`) |
| `stock_reservations` | `reservation_id` (`UUID`) | `stores` `RESTRICT`, `products` `RESTRICT`, `customer_profiles` `RESTRICT` | `locked_qty > 0`, `pickup_pin CHAR(4)`, `status IN ('ACTIVE', 'FULFILLED', 'EXPIRED', 'CANCELLED')`, `expires_at TIMESTAMPTZ` |

</details>

<details>
<summary><strong>4. OCR Correction Memory &amp; Unmet Demand Analytics</strong></summary>

| Table | Primary Key | Foreign Keys &amp; Delete Rule | Notable Constraints / Columns |
| :--- | :--- | :--- | :--- |
| `shop_ocr_corrections` | `(store_id, raw_ocr_norm)` | `stores` `CASCADE`, `products` `CASCADE` | `hit_count INT DEFAULT 1` tracks per-shop recurring bill shorthand |
| `unmet_search_logs` | `id` (`UUID`) | — | Standalone demand log: `geohash_prefix`, `query_text`, `requested_qty`, `max_found_qty`, `session_id`, `created_at` |

</details>

### Key Indexes & Integrity Rules

| Index Name | Table | Type | Purpose |
| :--- | :--- | :--- | :--- |
| `idx_stores_location` | `stores` | `GIST` on `location` | Meter-accurate PostGIS radius queries (`ST_DWithin`, `ST_Distance`) |
| `idx_stores_seller_id` | `stores` | B-tree on `seller_id` | Fast seller-scoped store listings & offboarding cascades |
| `idx_products_attributes` | `products` | `GIN` on `attributes` | Fast filtering on flexible `JSONB` product specs |
| `uniq_active_user_item_lock` | `stock_reservations` | Partial `UNIQUE` (`WHERE status = 'ACTIVE'`) | Prevents one customer from double-locking the same item at the same store |
| `idx_active_reservations_expires_at` | `stock_reservations` | Partial B-tree (`WHERE status = 'ACTIVE'`) | Fast expiry sweep without scanning historical reservations |

> **Seed Data:** [db/init.sql](db/init.sql) ships with sample data for local development: 50 customers, 50 sellers, 3 admins, 50 stores across Indian cities, 50 canonical products, 55 inventory rows, 50 reservations across all statuses, 50 OCR correction mappings, and 50 unmet search logs.

---

## Implemented API Endpoints

| Method | Path | Access | Status Codes | Summary |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/health/db` | Public | `200` | Verifies PostgreSQL connection (`SELECT 1`) |
| `POST` | `/api/v1/auth/signup/customer` | Public | `201`, `409` | Creates user + `customer_profiles` row and returns JWT |
| `POST` | `/api/v1/auth/signup/seller` | Public | `201`, `409` | Creates user + `seller_profiles` row and returns JWT |
| `POST` | `/api/v1/auth/token` | Public | `200`, `401` | OAuth2 password login (`username` = 10-digit mobile) |
| `GET` | `/api/v1/users/me` | Authenticated | `200`, `401` | Returns caller's `name`, `mobile`, `email` |
| `PATCH` | `/api/v1/users/me/update` | Authenticated | `200`, `401`, `409` | Updates `name` and/or `email` (`mobile` immutable) |
| `DELETE` | `/api/v1/users/me` | Authenticated | `204`, `401` | Soft-deletes user & cascades `is_active = FALSE, is_open = FALSE` to owned stores |
| `GET` | `/api/v1/admin/users` | `ADMIN` | `200`, `403` | Lists all users (newest first) |
| `GET` | `/api/v1/admin/users/{id}` | `ADMIN` | `200`, `403`, `404` | Gets single user details |
| `PATCH` | `/api/v1/admin/users/{id}` | `ADMIN` | `200`, `403`, `404`, `409` | Updates any user's `name`, `email`, `mobile`, `is_active` |
| `DELETE` | `/api/v1/admin/users/{id}` | `ADMIN` | `204`, `403`, `404`, `409` | Hard-deletes user (`409` if referenced by stores/reservations) |
| `POST` | `/api/v1/stores` | `SELLER` | `201`, `403` | Creates seller-owned store with PostGIS point (`lat`/`lon`) |
| `GET` | `/api/v1/stores` | `SELLER` | `200`, `403` | Lists caller's active stores |
| `GET` | `/api/v1/stores/{store_id}` | `SELLER` | `200`, `403`, `404` | Gets single active store owned by caller |
| `PATCH` | `/api/v1/stores/{store_id}` | `SELLER` | `200`, `400`, `403`, `404` | Partial update; `lat` and `lon` must be supplied together |
| `DELETE` | `/api/v1/stores/{store_id}` | `SELLER` | `204`, `403`, `404` | Soft-deletes store (`is_active = FALSE, is_open = FALSE`); hides `is_active` from seller schemas |

> Note: `backend/app/routers/customers.py` and `backend/app/routers/sellers.py` are placeholders (currently commented out in `main.py`).

---

## Roadmap & Progress

The MVP is organized into **5 phases** (Phase 2 split into 3 parts):

| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 1** | Auth auto-login on signup, RBAC, user self-service soft-delete (w/ store cascade), admin user CRUD | **Done** (`62adcfb`) |
| **Phase 2 — Part 1** | Resource-based seller store CRUD (`/api/v1/stores`) with `lat`/`lon` validation and hidden `is_active` | **Done** (`920c4dd`) |
| **Phase 2 — Part 2** | `asyncpg` JSONB codec, canonical `products` CRUD (`/api/v1/products`, admin writes), seller `store_inventory` link (`/api/v1/stores/{store_id}/inventory`) | Planned |
| **Phase 2 — Part 3** | Reusable PostGIS helper (`geo.py`), `ST_DWithin` / `ST_Distance` queries, admin store listing with `lat`/`lon`/`radius_m` filters | Planned |
| **Phase 3** | Customer nearby-store discovery, atomic 15-min `stock_reservations` (`SELECT ... FOR UPDATE`), cancel, and seller PIN fulfillment | Planned |
| **Phase 4** | Wire Typesense (typo-tolerant product search + `unmet_search_logs`) and/or Valkey/Redis (geo-caching & reservation TTL expiration) | Planned |
| **Phase 5** | Automated `pytest` suite (RBAC, ownership isolation, concurrent last-unit reservation race test) + deployment | Planned |

---

## Future Improvements & Planned Features

### Near-Term Enhancements 
- **Password change & email verification** endpoints (noted in `backend/app/routers/users.py`)
- **Admin role management** — endpoint to promote/manage admin accounts (noted in `backend/app/routers/admin.py`)
- **Shared resource authorization (`SellerOrAdminDep` / `CustomerOrAdminDep`)** — widen existing resource routes (`/api/v1/stores`, `/api/v1/stores/{store_id}/inventory`, `/api/v1/reservations`) using explicit role allow-lists without changing URLs
- **Admin store editing & `is_active` management** — separate `AdminStoreUpdate` / `StoreWithDistanceOutput` schemas so admins can inspect/restore soft-deleted stores
- **Schema migrations** — introduce versioned migrations (e.g., Alembic or SQL migration runner) alongside `db/init.sql`
- **Pagination, rate limiting & structured logging** across list endpoints
- **Profile picture upload handling** (`users.profile_pic`) and refresh-token / OAuth flows

### Post-MVP Product Features
- **Bill-photo OCR ingestion pipeline** — extract line items from kirana bills, match via `shop_ocr_corrections` and `products.phonetic_tokens`, and update `store_inventory` with decaying `confidence_score`
- **Seller product suggestion workflow** — allow sellers to propose new canonical products (`pending` / `approved` / `rejected` review queue for admins)
- **Seller custom product overrides** — local product names, custom pricing, and custom store photos
- **Super-admin hierarchy** — restrict standard admins from editing/deleting other admins
- **Unmet-demand analytics & order density** — surface high-demand `geohash_prefix` gaps to sellers and admins (including order density filters on admin store listings)
- **Web / mobile frontend** — customer discovery/reservation UI, seller fulfillment & bill-upload dashboard, admin catalog console

### Open Edge Cases Being Tracked
1. **Last-unit contention policy:** Tie-breaking / priority rule when two customers try to lock the final unit at the same instant (planned to enforce first-committed transaction via `SELECT ... FOR UPDATE` + `409 Conflict`).
2. **Active reservations on store deactivation:** How to automatically cancel/notify customers with `ACTIVE` holds when a seller soft-deletes a store or deactivates their account.
3. **Multi-seller store ownership:** Evaluating whether a single store should later support multiple linked seller/staff accounts instead of a single `stores.seller_id`.

---

## Local Development Setup

### Prerequisites
- [Docker Desktop](https://www.docker.com/products/docker-desktop/)
- Python `3.13+` and [`uv`](https://docs.astral.sh/uv/)

### 1. Environment Variables
Create a `.env` file in the repository root (already git-ignored; never commit real secrets):

```env
POSTGRES_DB=openshutter
POSTGRES_USER=openshutter_app
POSTGRES_PASSWORD=change_me
POSTGRES_HOST=localhost
POSTGRES_PORT=5432

REDIS_PORT=6379

TYPESENSE_API_KEY=change_me
TYPESENSE_PORT=8108

JWT_SECRET_KEY=replace_with_a_long_random_secret
JWT_ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=30
```

> **Note:** If port `5432` is already occupied on your machine, set `POSTGRES_PORT=5433` (both Docker Compose and `backend/app/db.py` read this value).

### 2. Start Infrastructure Services

```bash
docker compose up -d
```

This starts:
- `openshutter_db` — PostgreSQL 18 + PostGIS 3.7 (auto-runs [db/init.sql](db/init.sql) on first volume initialization)
- `openshutter_redis` — Valkey 8
- `openshutter_search` — Typesense 30.2

### 3. Install Dependencies & Run the API

```bash
uv sync
uv run fastapi dev backend/app/main.py
```

- Interactive Swagger UI: `http://127.0.0.1:8000/docs`
- DB Health Check: `http://127.0.0.1:8000/health/db`

---

## Repository Structure

```text
OpenShutter/
├── backend/
│   └── app/
│       ├── main.py              # FastAPI app, lifespan DB pool, router mounting
│       ├── db.py                # Pydantic settings & asyncpg pool helpers
│       ├── dependencies.py      # DbDep, JWT user lookup, require_roles RBAC guards
│       ├── security.py          # bcrypt hashing & PyJWT encode/decode
│       ├── schemas.py           # Request/response Pydantic models
│       ├── models.py            # Placeholder (currently using raw asyncpg SQL)
│       └── routers/
│           ├── auth.py          # Signup (customer/seller w/ auto-login) & /token login
│           ├── users.py         # /me get, update, soft-delete (cascades to stores)
│           ├── admin.py         # Admin user management (list/get/patch/hard-delete)
│           ├── stores.py        # Seller-owned store CRUD (PostGIS lat/lon)
│           ├── customers.py     # Stub (Phase 3: nearby search & reservations)
│           └── sellers.py       # Stub (Phase 3/post-MVP: fulfillment & OCR)
├── db/
│   └── init.sql                 # Full schema, extensions, constraints, indexes & seed data
├── docker-compose.yml           # PostGIS, Valkey, and Typesense services
├── pyproject.toml               # Python dependencies (managed via uv)
└── uv.lock
```
