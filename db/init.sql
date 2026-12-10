CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE stores (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name            TEXT NOT NULL,
    store_type      TEXT NOT NULL CHECK (store_type IN ('POS_SYNCED', 'KIRANA_BILL')),
    location        GEOGRAPHY(POINT, 4326) NOT NULL,
    address         TEXT NOT NULL,
    open_time       TIME NOT NULL DEFAULT '08:00',
    close_time      TIME NOT NULL DEFAULT '23:00',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_stores_location ON stores USING GIST (location);

CREATE TABLE products (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ean_barcode        TEXT UNIQUE,
    canonical_heading  TEXT NOT NULL,
    title              TEXT NOT NULL,
    brand              TEXT NOT NULL,
    attributes         JSONB NOT NULL DEFAULT '{}'::jsonb,
    phonetic_tokens    TEXT NOT NULL DEFAULT '',
    created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_products_attributes ON products USING GIN (attributes);

CREATE TABLE store_inventory (
    store_id             UUID REFERENCES stores(id) ON DELETE CASCADE,
    product_id           UUID REFERENCES products(id) ON DELETE CASCADE,
    total_physical_qty   INT NOT NULL CHECK (total_physical_qty >= 0),
    reserved_qty         INT NOT NULL DEFAULT 0 CHECK (reserved_qty >= 0),
    active_lockers_count INT NOT NULL DEFAULT 0 CHECK (active_lockers_count >= 0),
    available_qty        INT GENERATED ALWAYS AS (total_physical_qty - reserved_qty) STORED,
    confidence_score     NUMERIC(3,2) NOT NULL DEFAULT 1.00,
    last_restocked_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (store_id, product_id),
    CHECK (reserved_qty <= total_physical_qty)
);

CREATE TABLE stock_reservations (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    store_id     UUID NOT NULL REFERENCES stores(id),
    product_id   UUID NOT NULL REFERENCES products(id),
    user_id      TEXT NOT NULL,
    locked_qty   INT NOT NULL CHECK (locked_qty > 0),
    pickup_pin   CHAR(4) NOT NULL,
    status       TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'FULFILLED', 'EXPIRED', 'CANCELLED')),
    expires_at   TIMESTAMPTZ NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX uniq_active_user_item_lock
ON stock_reservations (store_id, product_id, user_id)
WHERE status = 'ACTIVE';

CREATE TABLE shop_ocr_corrections (
    store_id        UUID REFERENCES stores(id) ON DELETE CASCADE,
    raw_ocr_norm    TEXT NOT NULL,
    product_id      UUID REFERENCES products(id) ON DELETE CASCADE,
    hit_count       INT NOT NULL DEFAULT 1,
    PRIMARY KEY (store_id, raw_ocr_norm)
);

CREATE TABLE unmet_search_logs (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    geohash_prefix  TEXT NOT NULL,
    query_text      TEXT NOT NULL,
    requested_qty   INT NOT NULL DEFAULT 1,
    max_found_qty   INT NOT NULL DEFAULT 0,
    session_id      TEXT NOT NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO stores (id, name, store_type, location, address) VALUES
('11111111-1111-1111-1111-111111111111', 'Smart Point Express - Sector 18', 'POS_SYNCED',
 ST_SetSRID(ST_MakePoint(77.3210, 28.5708), 4326)::geography, 'Block G, Sector 18 Market'),
('22222222-2222-2222-2222-222222222222', 'Gupta General & Party Store', 'KIRANA_BILL',
 ST_SetSRID(ST_MakePoint(77.3245, 28.5721), 4326)::geography, 'Shop 14, Main Market Lane');

INSERT INTO products (id, ean_barcode, canonical_heading, title, brand, attributes, phonetic_tokens) VALUES
('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '8901030891234', 'Face Wash & Cleansers',
 'DermaPure 5% Salicylic Acid Face Wash with Tea Extract & Turmeric (100ml)', 'DermaPure',
 '{"salicylic_acid": "5%", "extracts": ["tea", "turmeric"], "volume_ml": 100}'::jsonb,
 'TRMPR SLSLK AST FS WX T EKSTRKT TRMRK'),
('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '8904012398765', 'Disposable Cups & Glasses',
 'EcoServe Heavy-Duty Plastic Disposable Glasses (Pack of 50)', 'EcoServe',
 '{"material": "plastic", "pack_size": 50, "capacity_ml": 200}'::jsonb,
 'EKSRF HFT PLSTK TSPSPL KLSS'),
('cccccccc-cccc-cccc-cccc-cccccccccccc', '8904012399999', 'Tissue Napkins',
 'SoftTouch 2-Ply Party Tissue Napkins (Pack of 100)', 'SoftTouch',
 '{"ply": 2, "pack_size": 100}'::jsonb,
 'SFTTX PL PRT TX NPKNS');

INSERT INTO store_inventory (store_id, product_id, total_physical_qty, confidence_score) VALUES
('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 4, 1.00),
('11111111-1111-1111-1111-111111111111', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 6, 1.00),
('22222222-2222-2222-2222-222222222222', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 15, 0.88),
('22222222-2222-2222-2222-222222222222', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 5, 0.85);