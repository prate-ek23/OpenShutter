CREATE EXTENSION IF NOT EXISTS postgis;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Users & Role / Profile Tables
CREATE TABLE IF NOT EXISTS users (
    user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    mobile TEXT NOT NULL UNIQUE,
    email TEXT NOT NULL UNIQUE,
    password TEXT NOT NULL,
    profile_pic TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS seller_profiles (
    user_id UUID PRIMARY KEY REFERENCES users(user_id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS customer_profiles (
    user_id UUID PRIMARY KEY REFERENCES users(user_id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS admin_profiles (
    user_id UUID PRIMARY KEY REFERENCES users(user_id) ON DELETE CASCADE
);

-- 2. Stores (POS-synced supermarkets + bill-photo kiranas, linked to sellers)
CREATE TABLE IF NOT EXISTS stores (
    store_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    seller_id UUID NOT NULL REFERENCES seller_profiles(user_id) ON DELETE RESTRICT,
    name TEXT NOT NULL,
    store_type TEXT NOT NULL CHECK (store_type IN ('POS_SYNCED', 'KIRANA_BILL')),
    location GEOGRAPHY(POINT, 4326) NOT NULL,
    address TEXT NOT NULL,
    is_open BOOLEAN NOT NULL DEFAULT TRUE,
    open_time TIME NOT NULL DEFAULT '08:00',
    close_time TIME NOT NULL DEFAULT '23:00',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_stores_location ON stores USING GIST (location);

CREATE INDEX IF NOT EXISTS idx_stores_seller_id ON stores (seller_id);

-- 3. Canonical Product Catalog
CREATE TABLE IF NOT EXISTS products (
    product_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ean_barcode TEXT UNIQUE,
    canonical_heading TEXT NOT NULL,
    title TEXT NOT NULL,
    brand TEXT NOT NULL,
    attributes JSONB NOT NULL DEFAULT '{}'::jsonb,
    phonetic_tokens TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_products_attributes ON products USING GIN (attributes);

-- 4. Live Store Inventory & Two-Way Lock Counters
CREATE TABLE IF NOT EXISTS store_inventory (
    store_id UUID NOT NULL REFERENCES stores(store_id) ON DELETE CASCADE,
    product_id UUID NOT NULL REFERENCES products(product_id) ON DELETE CASCADE,
    total_physical_qty INT NOT NULL CHECK (total_physical_qty >= 0),
    reserved_qty INT NOT NULL DEFAULT 0 CHECK (reserved_qty >= 0),
    active_lockers_count INT NOT NULL DEFAULT 0 CHECK (active_lockers_count >= 0),
    available_qty INT GENERATED ALWAYS AS (total_physical_qty - reserved_qty) STORED,
    confidence_score NUMERIC(3, 2) NOT NULL DEFAULT 1.00 CHECK (
        confidence_score >= 0
        AND confidence_score <= 1
    ),
    last_restocked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (store_id, product_id),
    CHECK (reserved_qty <= total_physical_qty)
);

-- 5. 15-Minute Stock Reservations
CREATE TABLE IF NOT EXISTS stock_reservations (
    reservation_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    store_id UUID NOT NULL REFERENCES stores(store_id) ON DELETE RESTRICT,
    product_id UUID NOT NULL REFERENCES products(product_id) ON DELETE RESTRICT,
    user_id UUID NOT NULL REFERENCES customer_profiles(user_id) ON DELETE RESTRICT,
    locked_qty INT NOT NULL CHECK (locked_qty > 0),
    pickup_pin CHAR(4) NOT NULL,
    STATUS TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (
        STATUS IN ('ACTIVE', 'FULFILLED', 'EXPIRED', 'CANCELLED')
    ),
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uniq_active_user_item_lock ON stock_reservations (store_id, product_id, user_id)
WHERE STATUS = 'ACTIVE';

CREATE INDEX IF NOT EXISTS idx_active_reservations_expires_at ON stock_reservations (expires_at)
WHERE STATUS = 'ACTIVE';

-- 6. Per-Shop OCR Correction Backup & Unmet Demand Log
CREATE TABLE IF NOT EXISTS shop_ocr_corrections (
    store_id UUID NOT NULL REFERENCES stores(store_id) ON DELETE CASCADE,
    raw_ocr_norm TEXT NOT NULL,
    product_id UUID NOT NULL REFERENCES products(product_id) ON DELETE CASCADE,
    hit_count INT NOT NULL DEFAULT 1,
    PRIMARY KEY (store_id, raw_ocr_norm)
);

CREATE TABLE IF NOT EXISTS unmet_search_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    geohash_prefix TEXT NOT NULL,
    query_text TEXT NOT NULL,
    requested_qty INT NOT NULL DEFAULT 1,
    max_found_qty INT NOT NULL DEFAULT 0,
    session_id TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Seed Data (Note: ST_MakePoint takes LONGITUDE first, LATITUDE second)
-- 1a. Customers (50 rows -> users)
INSERT INTO users (
        user_id,
        name,
        mobile,
        email,
        is_active,
        password,
        created_at
    )
VALUES (
        'c0000000-0000-0000-0000-000000000001',
        'Aarav Sharma',
        '9810000001',
        'aarav.sharma@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000001',
        NOW() - INTERVAL '45 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000002',
        'Priya Verma',
        '9810000002',
        'priya.verma@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000002',
        NOW() - INTERVAL '44 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000003',
        'Rohan Mehta',
        '9810000003',
        'rohan.mehta@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000003',
        NOW() - INTERVAL '43 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000004',
        'Ananya Iyer',
        '9810000004',
        'ananya.iyer@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000004',
        NOW() - INTERVAL '42 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000005',
        'Kabir Nair',
        '9810000005',
        'kabir.nair@example.com',
        FALSE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000005',
        NOW() - INTERVAL '41 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000006',
        'Sneha Kapoor',
        '9810000006',
        'sneha.kapoor@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000006',
        NOW() - INTERVAL '40 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000007',
        'Vikram Joshi',
        '9810000007',
        'vikram.joshi@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000007',
        NOW() - INTERVAL '39 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000008',
        'Meera Kulkarni',
        '9810000008',
        'meera.kulkarni@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000008',
        NOW() - INTERVAL '38 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000009',
        'Aditya Malhotra',
        '9810000009',
        'aditya.malhotra@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000009',
        NOW() - INTERVAL '37 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000010',
        'Neha Bansal',
        '9810000010',
        'neha.bansal@example.com',
        FALSE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000010',
        NOW() - INTERVAL '36 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000011',
        'Siddharth Rao',
        '9810000011',
        'siddharth.rao@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000011',
        NOW() - INTERVAL '35 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000012',
        'Pooja Deshmukh',
        '9810000012',
        'pooja.deshmukh@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000012',
        NOW() - INTERVAL '34 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000013',
        'Arjun Menon',
        '9810000013',
        'arjun.menon@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000013',
        NOW() - INTERVAL '33 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000014',
        'Divya Chatterjee',
        '9810000014',
        'divya.chatterjee@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000014',
        NOW() - INTERVAL '32 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000015',
        'Karan Bhatia',
        '9810000015',
        'karan.bhatia@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000015',
        NOW() - INTERVAL '31 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000016',
        'Riya Sengupta',
        '9810000016',
        'riya.sengupta@example.com',
        FALSE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000016',
        NOW() - INTERVAL '30 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000017',
        'Nikhil Agarwal',
        '9810000017',
        'nikhil.agarwal@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000017',
        NOW() - INTERVAL '29 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000018',
        'Tanvi Saxena',
        '9810000018',
        'tanvi.saxena@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000018',
        NOW() - INTERVAL '28 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000019',
        'Manish Tiwari',
        '9810000019',
        'manish.tiwari@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000019',
        NOW() - INTERVAL '27 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000020',
        'Shruti Mishra',
        '9810000020',
        'shruti.mishra@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000020',
        NOW() - INTERVAL '26 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000021',
        'Varun Khanna',
        '9810000021',
        'varun.khanna@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000021',
        NOW() - INTERVAL '25 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000022',
        'Ishita Roy',
        '9810000022',
        'ishita.roy@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000022',
        NOW() - INTERVAL '24 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000023',
        'Rahul Chauhan',
        '9810000023',
        'rahul.chauhan@example.com',
        FALSE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000023',
        NOW() - INTERVAL '23 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000024',
        'Kavya Reddy',
        '9810000024',
        'kavya.reddy@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000024',
        NOW() - INTERVAL '22 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000025',
        'Deepak Yadav',
        '9810000025',
        'deepak.yadav@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000025',
        NOW() - INTERVAL '21 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000026',
        'Nandini Bose',
        '9810000026',
        'nandini.bose@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000026',
        NOW() - INTERVAL '20 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000027',
        'Gaurav Sinha',
        '9810000027',
        'gaurav.sinha@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000027',
        NOW() - INTERVAL '19 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000028',
        'Aditi Gokhale',
        '9810000028',
        'aditi.gokhale@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000028',
        NOW() - INTERVAL '18 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000029',
        'Harshvardhan Gill',
        '9810000029',
        'harsh.gill@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000029',
        NOW() - INTERVAL '17 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000030',
        'Sanya Arora',
        '9810000030',
        'sanya.arora@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000030',
        NOW() - INTERVAL '16 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000031',
        'Pranav Kulkarni',
        '9810000031',
        'pranav.k@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000031',
        NOW() - INTERVAL '15 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000032',
        'Ritika Jain',
        '9810000032',
        'ritika.jain@example.com',
        FALSE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000032',
        NOW() - INTERVAL '14 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000033',
        'Yashwant Patel',
        '9810000033',
        'yashwant.patel@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000033',
        NOW() - INTERVAL '13 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000034',
        'Simran Kaur',
        '9810000034',
        'simran.kaur@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000034',
        NOW() - INTERVAL '12 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000035',
        'Abhishek Dubey',
        '9810000035',
        'abhishek.dubey@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000035',
        NOW() - INTERVAL '11 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000036',
        'Mitali Shah',
        '9810000036',
        'mitali.shah@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000036',
        NOW() - INTERVAL '10 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000037',
        'Tushar Soni',
        '9810000037',
        'tushar.soni@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000037',
        NOW() - INTERVAL '9 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000038',
        'Pallavi Hegde',
        '9810000038',
        'pallavi.hegde@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000038',
        NOW() - INTERVAL '8 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000039',
        'Kunal Bajaj',
        '9810000039',
        'kunal.bajaj@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000039',
        NOW() - INTERVAL '7 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000040',
        'Swati Krishnan',
        '9810000040',
        'swati.krishnan@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000040',
        NOW() - INTERVAL '6 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000041',
        'Devansh Trivedi',
        '9810000041',
        'devansh.trivedi@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000041',
        NOW() - INTERVAL '5 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000042',
        'Aishwarya Nambiar',
        '9810000042',
        'aishwarya.n@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000042',
        NOW() - INTERVAL '4 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000043',
        'Mayank Goel',
        '9810000043',
        'mayank.goel@example.com',
        FALSE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000043',
        NOW() - INTERVAL '4 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000044',
        'Bhavna Rawat',
        '9810000044',
        'bhavna.rawat@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000044',
        NOW() - INTERVAL '3 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000045',
        'Rishabh Vohra',
        '9810000045',
        'rishabh.vohra@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000045',
        NOW() - INTERVAL '3 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000046',
        'Charu Dutta',
        '9810000046',
        'charu.dutta@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000046',
        NOW() - INTERVAL '2 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000047',
        'Omkar Deshpande',
        '9810000047',
        'omkar.d@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000047',
        NOW() - INTERVAL '2 days'
    ),
    (
        'c0000000-0000-0000-0000-000000000048',
        'Zoya Siddiqui',
        '9810000048',
        'zoya.siddiqui@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000048',
        NOW() - INTERVAL '1 day'
    ),
    (
        'c0000000-0000-0000-0000-000000000049',
        'Farhan Qureshi',
        '9810000049',
        'farhan.qureshi@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000049',
        NOW() - INTERVAL '12 hours'
    ),
    (
        'c0000000-0000-0000-0000-000000000050',
        'Niharika Sen',
        '9810000050',
        'niharika.sen@example.com',
        TRUE,
        '$2b$12$seedhashcustomer00000000000000000000000000000000050',
        NOW() - INTERVAL '3 hours'
    );

-- 1b. Sellers (50 rows -> users)
INSERT INTO users (
        user_id,
        name,
        mobile,
        email,
        password,
        profile_pic,
        is_active,
        created_at
    )
VALUES (
        'a0000000-0000-0000-0000-000000000001',
        'Rajesh Gupta',
        '9820000001',
        'rajesh.gupta@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000001',
        'sellers/avatars/seller-01.jpg',
        TRUE,
        NOW() - INTERVAL '90 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000002',
        'Suresh Bansal',
        '9820000002',
        'suresh.bansal@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000002',
        'sellers/avatars/seller-02.jpg',
        TRUE,
        NOW() - INTERVAL '88 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000003',
        'Mahesh Aggarwal',
        '9820000003',
        'mahesh.aggarwal@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000003',
        'sellers/avatars/seller-03.jpg',
        TRUE,
        NOW() - INTERVAL '86 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000004',
        'Anita Mittal',
        '9820000004',
        'anita.mittal@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000004',
        'sellers/avatars/seller-04.jpg',
        TRUE,
        NOW() - INTERVAL '84 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000005',
        'Ramesh Yadav',
        '9820000005',
        'ramesh.yadav@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000005',
        'sellers/avatars/seller-05.jpg',
        TRUE,
        NOW() - INTERVAL '82 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000006',
        'Vinod Jain',
        '9820000006',
        'vinod.jain@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000006',
        'sellers/avatars/seller-06.jpg',
        TRUE,
        NOW() - INTERVAL '80 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000007',
        'Sunita Verma',
        '9820000007',
        'sunita.verma@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000007',
        'sellers/avatars/seller-07.jpg',
        TRUE,
        NOW() - INTERVAL '78 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000008',
        'Dinesh Chaudhary',
        '9820000008',
        'dinesh.chaudhary@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000008',
        'sellers/avatars/seller-08.jpg',
        FALSE,
        NOW() - INTERVAL '76 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000009',
        'Prakash Nair',
        '9820000009',
        'prakash.nair@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000009',
        'sellers/avatars/seller-09.jpg',
        TRUE,
        NOW() - INTERVAL '74 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000010',
        'Harish Shetty',
        '9820000010',
        'harish.shetty@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000010',
        'sellers/avatars/seller-10.jpg',
        TRUE,
        NOW() - INTERVAL '72 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000011',
        'Kamlesh Patel',
        '9820000011',
        'kamlesh.patel@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000011',
        'sellers/avatars/seller-11.jpg',
        TRUE,
        NOW() - INTERVAL '70 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000012',
        'Rekha Malhotra',
        '9820000012',
        'rekha.malhotra@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000012',
        'sellers/avatars/seller-12.jpg',
        TRUE,
        NOW() - INTERVAL '68 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000013',
        'Sanjay Kapoor',
        '9820000013',
        'sanjay.kapoor@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000013',
        'sellers/avatars/seller-13.jpg',
        TRUE,
        NOW() - INTERVAL '66 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000014',
        'Mukesh Goel',
        '9820000014',
        'mukesh.goel@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000014',
        'sellers/avatars/seller-14.jpg',
        TRUE,
        NOW() - INTERVAL '64 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000015',
        'Geeta Kulkarni',
        '9820000015',
        'geeta.kulkarni@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000015',
        'sellers/avatars/seller-15.jpg',
        TRUE,
        NOW() - INTERVAL '62 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000016',
        'Ashok Singhal',
        '9820000016',
        'ashok.singhal@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000016',
        'sellers/avatars/seller-16.jpg',
        FALSE,
        NOW() - INTERVAL '60 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000017',
        'Nitin Arora',
        '9820000017',
        'nitin.arora@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000017',
        'sellers/avatars/seller-17.jpg',
        TRUE,
        NOW() - INTERVAL '58 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000018',
        'Kiran Joshi',
        '9820000018',
        'kiran.joshi@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000018',
        'sellers/avatars/seller-18.jpg',
        TRUE,
        NOW() - INTERVAL '56 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000019',
        'Tarun Khanna',
        '9820000019',
        'tarun.khanna@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000019',
        'sellers/avatars/seller-19.jpg',
        TRUE,
        NOW() - INTERVAL '54 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000020',
        'Meena Deshmukh',
        '9820000020',
        'meena.deshmukh@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000020',
        'sellers/avatars/seller-20.jpg',
        TRUE,
        NOW() - INTERVAL '52 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000021',
        'Pankaj Tiwari',
        '9820000021',
        'pankaj.tiwari@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000021',
        'sellers/avatars/seller-21.jpg',
        TRUE,
        NOW() - INTERVAL '50 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000022',
        'Alka Rastogi',
        '9820000022',
        'alka.rastogi@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000022',
        'sellers/avatars/seller-22.jpg',
        TRUE,
        NOW() - INTERVAL '48 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000023',
        'Yogesh Sharma',
        '9820000023',
        'yogesh.sharma@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000023',
        'sellers/avatars/seller-23.jpg',
        TRUE,
        NOW() - INTERVAL '46 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000024',
        'Bharti Garg',
        '9820000024',
        'bharti.garg@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000024',
        'sellers/avatars/seller-24.jpg',
        TRUE,
        NOW() - INTERVAL '44 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000025',
        'Naveen Reddy',
        '9820000025',
        'naveen.reddy@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000025',
        'sellers/avatars/seller-25.jpg',
        TRUE,
        NOW() - INTERVAL '42 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000026',
        'Seema Chawla',
        '9820000026',
        'seema.chawla@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000026',
        'sellers/avatars/seller-26.jpg',
        TRUE,
        NOW() - INTERVAL '40 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000027',
        'Ajay Saxena',
        '9820000027',
        'ajay.saxena@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000027',
        'sellers/avatars/seller-27.jpg',
        TRUE,
        NOW() - INTERVAL '38 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000028',
        'Lata Menon',
        '9820000028',
        'lata.menon@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000028',
        'sellers/avatars/seller-28.jpg',
        FALSE,
        NOW() - INTERVAL '36 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000029',
        'Vivek Bhatnagar',
        '9820000029',
        'vivek.bhatnagar@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000029',
        'sellers/avatars/seller-29.jpg',
        TRUE,
        NOW() - INTERVAL '34 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000030',
        'Savita Rao',
        '9820000030',
        'savita.rao@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000030',
        'sellers/avatars/seller-30.jpg',
        TRUE,
        NOW() - INTERVAL '32 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000031',
        'Gopal Krishna',
        '9820000031',
        'gopal.krishna@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000031',
        'sellers/avatars/seller-31.jpg',
        TRUE,
        NOW() - INTERVAL '30 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000032',
        'Manju Lata',
        '9820000032',
        'manju.lata@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000032',
        'sellers/avatars/seller-32.jpg',
        TRUE,
        NOW() - INTERVAL '28 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000033',
        'Rakesh Sood',
        '9820000033',
        'rakesh.sood@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000033',
        'sellers/avatars/seller-33.jpg',
        TRUE,
        NOW() - INTERVAL '26 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000034',
        'Vandana Mehta',
        '9820000034',
        'vandana.mehta@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000034',
        'sellers/avatars/seller-34.jpg',
        TRUE,
        NOW() - INTERVAL '24 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000035',
        'Deepak Tandon',
        '9820000035',
        'deepak.tandon@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000035',
        'sellers/avatars/seller-35.jpg',
        TRUE,
        NOW() - INTERVAL '22 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000036',
        'Preeti Sethi',
        '9820000036',
        'preeti.sethi@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000036',
        'sellers/avatars/seller-36.jpg',
        TRUE,
        NOW() - INTERVAL '20 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000037',
        'Sandeep Bedi',
        '9820000037',
        'sandeep.bedi@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000037',
        'sellers/avatars/seller-37.jpg',
        TRUE,
        NOW() - INTERVAL '18 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000038',
        'Renu Kaul',
        '9820000038',
        'renu.kaul@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000038',
        'sellers/avatars/seller-38.jpg',
        TRUE,
        NOW() - INTERVAL '16 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000039',
        'Kishore Babu',
        '9820000039',
        'kishore.babu@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000039',
        'sellers/avatars/seller-39.jpg',
        TRUE,
        NOW() - INTERVAL '14 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000040',
        'Usha Iyer',
        '9820000040',
        'usha.iyer@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000040',
        'sellers/avatars/seller-40.jpg',
        TRUE,
        NOW() - INTERVAL '12 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000041',
        'Mohit Mahajan',
        '9820000041',
        'mohit.mahajan@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000041',
        'sellers/avatars/seller-41.jpg',
        TRUE,
        NOW() - INTERVAL '10 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000042',
        'Nisha Pillai',
        '9820000042',
        'nisha.pillai@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000042',
        'sellers/avatars/seller-42.jpg',
        TRUE,
        NOW() - INTERVAL '9 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000043',
        'Satish Oberoi',
        '9820000043',
        'satish.oberoi@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000043',
        'sellers/avatars/seller-43.jpg',
        FALSE,
        NOW() - INTERVAL '8 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000044',
        'Shalini Grover',
        '9820000044',
        'shalini.grover@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000044',
        'sellers/avatars/seller-44.jpg',
        TRUE,
        NOW() - INTERVAL '7 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000045',
        'Hemant Negi',
        '9820000045',
        'hemant.negi@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000045',
        'sellers/avatars/seller-45.jpg',
        TRUE,
        NOW() - INTERVAL '6 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000046',
        'Rachna Sood',
        '9820000046',
        'rachna.sood@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000046',
        'sellers/avatars/seller-46.jpg',
        TRUE,
        NOW() - INTERVAL '5 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000047',
        'Anil Kulkarni',
        '9820000047',
        'anil.kulkarni@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000047',
        'sellers/avatars/seller-47.jpg',
        TRUE,
        NOW() - INTERVAL '4 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000048',
        'Jaya Chatterjee',
        '9820000048',
        'jaya.chatterjee@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000048',
        'sellers/avatars/seller-48.jpg',
        TRUE,
        NOW() - INTERVAL '3 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000049',
        'Imran Ansari',
        '9820000049',
        'imran.ansari@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000049',
        'sellers/avatars/seller-49.jpg',
        TRUE,
        NOW() - INTERVAL '2 days'
    ),
    (
        'a0000000-0000-0000-0000-000000000050',
        'Padma Subramanian',
        '9820000050',
        'padma.s@sellers.openshutter.in',
        '$2b$12$seedhashseller0000000000000000000000000000000000050',
        'sellers/avatars/seller-50.jpg',
        TRUE,
        NOW() - INTERVAL '1 day'
    );

-- 1c. Admins (3 rows -> users)
INSERT INTO users (
        user_id,
        name,
        mobile,
        email,
        password,
        is_active,
        created_at
    )
VALUES (
        'b0000000-0000-0000-0000-000000000001',
        'Admin Primary',
        '9830000001',
        'admin@openshutter.in',
        '$2b$12$seedhashadmin00000000000000000000000000000000000001',
        TRUE,
        NOW() - INTERVAL '120 days'
    ),
    (
        'b0000000-0000-0000-0000-000000000002',
        'Ops Moderator',
        '9830000002',
        'ops@openshutter.in',
        '$2b$12$seedhashadmin00000000000000000000000000000000000002',
        TRUE,
        NOW() - INTERVAL '95 days'
    ),
    (
        'b0000000-0000-0000-0000-000000000003',
        'Support Lead',
        '9830000003',
        'support@openshutter.in',
        '$2b$12$seedhashadmin00000000000000000000000000000000000003',
        TRUE,
        NOW() - INTERVAL '60 days'
    );

-- 1d. Role / Profile memberships for seeded customers, sellers & admins
INSERT INTO customer_profiles (user_id)
SELECT user_id
FROM users
WHERE user_id::text LIKE 'c0000000-%';

INSERT INTO seller_profiles (user_id)
SELECT user_id
FROM users
WHERE user_id::text LIKE 'a0000000-%';

INSERT INTO admin_profiles (user_id)
SELECT user_id
FROM users
WHERE user_id::text LIKE 'b0000000-%';

-- 2. Stores (50 rows: mix of POS_SYNCED and KIRANA_BILL across NCR, Bengaluru, Mumbai, Pune, etc.)
INSERT INTO stores (
        store_id,
        seller_id,
        name,
        store_type,
        location,
        address,
        is_open,
        open_time,
        close_time,
        is_active
    )
VALUES (
        '11111111-1111-1111-1111-111111111111',
        'a0000000-0000-0000-0000-000000000001',
        'Smart Point Express - Sector 18',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.3210, 28.5708), 4326)::geography,
        'Block G, Sector 18 Market, Noida',
        TRUE,
        '08:00',
        '23:00',
        TRUE
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'a0000000-0000-0000-0000-000000000002',
        'Gupta General & Party Store',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.3245, 28.5721), 4326)::geography,
        'Shop 14, Main Market Lane, Sector 18, Noida',
        TRUE,
        '07:30',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000003',
        'a0000000-0000-0000-0000-000000000003',
        'Aggarwal Mart & Provisions',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.3282, 28.5740), 4326)::geography,
        'B-12, Sector 27 Atta Market, Noida',
        TRUE,
        '07:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000004',
        'a0000000-0000-0000-0000-000000000004',
        'FreshBasket Supermarket - Sector 62',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.3649, 28.6279), 4326)::geography,
        'Tot Mall Ground Floor, Sector 62, Noida',
        TRUE,
        '08:00',
        '23:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000005',
        'a0000000-0000-0000-0000-000000000005',
        'Yadav Daily Needs Kirana',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.3510, 28.5842), 4326)::geography,
        'Plot 9, Sector 50 Central Market, Noida',
        TRUE,
        '06:30',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000006',
        'a0000000-0000-0000-0000-000000000006',
        'Jain Supermart - Indirapuram',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.3695, 28.6410), 4326)::geography,
        'Aditya City Centre, Indirapuram, Ghaziabad',
        TRUE,
        '09:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000007',
        'a0000000-0000-0000-0000-000000000007',
        'Verma Provision & Dairy',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.3150, 28.5912), 4326)::geography,
        'D-44, Sector 15, Noida',
        FALSE,
        '06:00',
        '21:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000008',
        'a0000000-0000-0000-0000-000000000008',
        'Chaudhary Corner Store',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.2954, 28.6098), 4326)::geography,
        'Pocket B, Mayur Vihar Phase 2, Delhi',
        FALSE,
        '08:00',
        '22:00',
        FALSE
    ),
    (
        '11111111-1111-1111-1111-000000000009',
        'a0000000-0000-0000-0000-000000000009',
        '24Seven Metro Mart - Connaught Place',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.2195, 28.6328), 4326)::geography,
        'Outer Circle Block M, Connaught Place, New Delhi',
        TRUE,
        '00:00',
        '23:59',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000010',
        'a0000000-0000-0000-0000-000000000010',
        'Shetty General & Medical Mart',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.2410, 28.5494), 4326)::geography,
        'M Block Market, Greater Kailash 1, New Delhi',
        TRUE,
        '08:30',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000011',
        'a0000000-0000-0000-0000-000000000011',
        'Patel Grofers & Kirana',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.2066, 28.5672), 4326)::geography,
        'Shop 5, Hauz Khas Enclave, New Delhi',
        TRUE,
        '07:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000012',
        'a0000000-0000-0000-0000-000000000012',
        'Modern Bazaar - Vasant Vihar',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.1605, 28.5562), 4326)::geography,
        'Basant Lok Market, Vasant Vihar, New Delhi',
        TRUE,
        '08:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000013',
        'a0000000-0000-0000-0000-000000000013',
        'Kapoor Baniya Bhandar',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.1904, 28.6519), 4326)::geography,
        'Main Ajmal Khan Road, Karol Bagh, New Delhi',
        TRUE,
        '08:00',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000014',
        'a0000000-0000-0000-0000-000000000014',
        'Goel Hypermarket - Rohini',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.1180, 28.7160), 4326)::geography,
        'Sector 7 Plaza, Rohini, New Delhi',
        TRUE,
        '09:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000015',
        'a0000000-0000-0000-0000-000000000015',
        'Kulkarni Kirana & Spice House',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.0825, 28.4950), 4326)::geography,
        'DLF Phase 2 Market, Gurugram',
        TRUE,
        '07:30',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000016',
        'a0000000-0000-0000-0000-000000000016',
        'Singhal Value Mart',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.0910, 28.4685), 4326)::geography,
        'Galleria Market, DLF Phase 4, Gurugram',
        FALSE,
        '09:00',
        '22:00',
        FALSE
    ),
    (
        '11111111-1111-1111-1111-000000000017',
        'a0000000-0000-0000-0000-000000000017',
        'Arora Night Owl Convenience',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.0725, 28.4595), 4326)::geography,
        'Sector 29 HUDA Market, Gurugram',
        TRUE,
        '10:00',
        '02:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000018',
        'a0000000-0000-0000-0000-000000000018',
        'Joshi Apna Kirana',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.0460, 28.4210), 4326)::geography,
        'Sohna Road Omaxe Mall Lane, Gurugram',
        TRUE,
        '07:00',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000019',
        'a0000000-0000-0000-0000-000000000019',
        'Khanna Superstore - Faridabad',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.3178, 28.4089), 4326)::geography,
        'Crown Interiorz Plaza, Sector 35, Faridabad',
        TRUE,
        '08:30',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000020',
        'a0000000-0000-0000-0000-000000000020',
        'Deshmukh Provision Center',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.3812, 28.5612), 4326)::geography,
        'Sector 75 Market Arcade, Noida',
        TRUE,
        '07:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000021',
        'a0000000-0000-0000-0000-000000000021',
        'Tiwari Gramin & Urban Kirana',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.4120, 28.5980), 4326)::geography,
        'Gaur City 1 Main Road, Greater Noida West',
        TRUE,
        '06:30',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000022',
        'a0000000-0000-0000-0000-000000000022',
        'Rastogi Fresh Foods',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.4538, 28.6692), 4326)::geography,
        'Raj Nagar District Centre, Ghaziabad',
        TRUE,
        '08:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000023',
        'a0000000-0000-0000-0000-000000000023',
        'Sharma Bandhu Kirana',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.2680, 28.6360), 4326)::geography,
        'Vikas Marg Laxmi Nagar, Delhi',
        TRUE,
        '07:30',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000024',
        'a0000000-0000-0000-0000-000000000024',
        'Garg Organic & Gourmet',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.2273, 28.6001), 4326)::geography,
        'Khan Market Middle Lane, New Delhi',
        TRUE,
        '09:00',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000025',
        'a0000000-0000-0000-0000-000000000025',
        'Reddy Mini Supermart - Indiranagar',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.6408, 12.9784), 4326)::geography,
        '100 Feet Road, Indiranagar, Bengaluru',
        TRUE,
        '07:00',
        '23:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000026',
        'a0000000-0000-0000-0000-000000000026',
        'Chawla Koramangala Store',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.6245, 12.9352), 4326)::geography,
        '4th Block 80 Feet Road, Koramangala, Bengaluru',
        TRUE,
        '07:30',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000027',
        'a0000000-0000-0000-0000-000000000027',
        'Saxena Express Mart - HSR',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.6387, 12.9121), 4326)::geography,
        '27th Main Road, HSR Layout Sector 1, Bengaluru',
        TRUE,
        '08:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000028',
        'a0000000-0000-0000-0000-000000000028',
        'Menon Nilgiris Corner',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.5946, 12.9716), 4326)::geography,
        'Church Street Corner, Bengaluru',
        FALSE,
        '08:00',
        '22:00',
        FALSE
    ),
    (
        '11111111-1111-1111-1111-000000000029',
        'a0000000-0000-0000-0000-000000000029',
        'Bhatnagar Everyday Store - Whitefield',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.7499, 12.9698), 4326)::geography,
        'ITPL Main Road, Whitefield, Bengaluru',
        TRUE,
        '08:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000030',
        'a0000000-0000-0000-0000-000000000030',
        'Savita Provisions - Jayanagar',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.5838, 12.9299), 4326)::geography,
        '11th Main 4th Block, Jayanagar, Bengaluru',
        TRUE,
        '06:30',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000031',
        'a0000000-0000-0000-0000-000000000031',
        'Gopal Krishna Department Store',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(77.5703, 13.0031), 4326)::geography,
        'Sampige Road, Malleswaram, Bengaluru',
        TRUE,
        '07:30',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000032',
        'a0000000-0000-0000-0000-000000000032',
        'Manju Kirana & Stationery',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(77.6101, 12.9166), 4326)::geography,
        'BTM Layout 2nd Stage, Bengaluru',
        TRUE,
        '07:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000033',
        'a0000000-0000-0000-0000-000000000033',
        'Sood Urban Pantry - Bandra',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(72.8311, 19.0596), 4326)::geography,
        'Hill Road, Bandra West, Mumbai',
        TRUE,
        '08:00',
        '23:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000034',
        'a0000000-0000-0000-0000-000000000034',
        'Mehta Super Kirana - Andheri',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(72.8362, 19.1364), 4326)::geography,
        'Lokhandwala Complex, Andheri West, Mumbai',
        TRUE,
        '07:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000035',
        'a0000000-0000-0000-0000-000000000035',
        'Tandon Smart Mart - Powai',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(72.9051, 19.1176), 4326)::geography,
        'Hiranandani Gardens, Powai, Mumbai',
        TRUE,
        '08:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000036',
        'a0000000-0000-0000-0000-000000000036',
        'Sethi Apna Bazaar - Dadar',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(72.8424, 19.0178), 4326)::geography,
        'Ranade Road, Dadar West, Mumbai',
        TRUE,
        '07:00',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000037',
        'a0000000-0000-0000-0000-000000000037',
        'Bedi QuickStop - Lower Parel',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(72.8258, 18.9977), 4326)::geography,
        'Senapati Bapat Marg, Lower Parel, Mumbai',
        TRUE,
        '08:30',
        '23:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000038',
        'a0000000-0000-0000-0000-000000000038',
        'Kaul General Store - Colaba',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(72.8315, 18.9067), 4326)::geography,
        'Shahid Bhagat Singh Road, Colaba, Mumbai',
        FALSE,
        '08:00',
        '21:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000039',
        'a0000000-0000-0000-0000-000000000039',
        'Kishore Retail Mart - Thane',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(72.9781, 19.2183), 4326)::geography,
        'Ghodbunder Road, Thane West',
        TRUE,
        '08:00',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000040',
        'a0000000-0000-0000-0000-000000000040',
        'Iyer Home Needs - Chembur',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(72.8997, 19.0522), 4326)::geography,
        'Diamond Garden, Chembur, Mumbai',
        TRUE,
        '07:30',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000041',
        'a0000000-0000-0000-0000-000000000041',
        'Mahajan City Mart - Koregaon Park',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(73.8937, 18.5362), 4326)::geography,
        'Lane 6, Koregaon Park, Pune',
        TRUE,
        '08:30',
        '23:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000042',
        'a0000000-0000-0000-0000-000000000042',
        'Pillai Kirana & Fresh - Baner',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(73.7868, 18.5590), 4326)::geography,
        'High Street Road, Baner, Pune',
        TRUE,
        '07:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000043',
        'a0000000-0000-0000-0000-000000000043',
        'Oberoi Value Store - Kothrud',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(73.8077, 18.5074), 4326)::geography,
        'Paud Road, Kothrud, Pune',
        FALSE,
        '08:00',
        '22:00',
        FALSE
    ),
    (
        '11111111-1111-1111-1111-000000000044',
        'a0000000-0000-0000-0000-000000000044',
        'Grover Daily Mart - Viman Nagar',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(73.9143, 18.5679), 4326)::geography,
        'Datta Mandir Chowk, Viman Nagar, Pune',
        TRUE,
        '07:30',
        '23:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000045',
        'a0000000-0000-0000-0000-000000000045',
        'Negi Hilltop Kirana - Wakad',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(73.7604, 18.5987), 4326)::geography,
        'Datta Mandir Road, Wakad, Pune',
        TRUE,
        '07:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000046',
        'a0000000-0000-0000-0000-000000000046',
        'Sood Neighbourhood Mart - Chandigarh',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(76.7794, 30.7333), 4326)::geography,
        'Sector 17 Plaza, Chandigarh',
        TRUE,
        '08:00',
        '22:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000047',
        'a0000000-0000-0000-0000-000000000047',
        'Kulkarni Sahakari Bhandar - Shivajinagar',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(73.8478, 18.5308), 4326)::geography,
        'FC Road, Shivajinagar, Pune',
        TRUE,
        '08:00',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'a0000000-0000-0000-0000-000000000048',
        'Chatterjee New Market Store - Kolkata',
        'KIRANA_BILL',
        ST_SetSRID(ST_MakePoint(88.3523, 22.5602), 4326)::geography,
        'Lindsay Street, New Market, Kolkata',
        TRUE,
        '07:30',
        '22:00',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000049',
        'a0000000-0000-0000-0000-000000000049',
        'Ansari Jubilee Provisions - Hyderabad',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(78.4071, 17.4326), 4326)::geography,
        'Road No 36, Jubilee Hills, Hyderabad',
        TRUE,
        '07:00',
        '23:30',
        TRUE
    ),
    (
        '11111111-1111-1111-1111-000000000050',
        'a0000000-0000-0000-0000-000000000050',
        'Subramanian Mylapore Mart - Chennai',
        'POS_SYNCED',
        ST_SetSRID(ST_MakePoint(80.2676, 13.0339), 4326)::geography,
        'Luz Church Road, Mylapore, Chennai',
        TRUE,
        '06:30',
        '22:30',
        TRUE
    );

-- 3. Canonical Product Catalog (50 rows)
INSERT INTO products (
        product_id,
        ean_barcode,
        canonical_heading,
        title,
        brand,
        attributes,
        phonetic_tokens
    )
VALUES (
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        '8901030891234',
        'Face Wash & Cleansers',
        'DermaPure 5% Salicylic Acid Face Wash with Tea Extract & Turmeric (100ml)',
        'DermaPure',
        '{"salicylic_acid": "5%", "extracts": ["tea", "turmeric"], "volume_ml": 100}'::jsonb,
        'TRMPR SLSLK AST FS WX T EKSTRKT TRMRK'
    ),
    (
        'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
        '8904012398765',
        'Disposable Cups & Glasses',
        'EcoServe Heavy-Duty Plastic Disposable Glasses (Pack of 50)',
        'EcoServe',
        '{"material": "plastic", "pack_size": 50, "capacity_ml": 200}'::jsonb,
        'EKSRF HFT PLSTK TSPSPL KLSS'
    ),
    (
        'cccccccc-cccc-cccc-cccc-cccccccccccc',
        '8904012399999',
        'Tissue Napkins',
        'SoftTouch 2-Ply Party Tissue Napkins (Pack of 100)',
        'SoftTouch',
        '{"ply": 2, "pack_size": 100}'::jsonb,
        'SFTTX PL PRT TX NPKNS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000004',
        '8901030891004',
        'Face Wash & Cleansers',
        'Cetaphil Gentle Skin Cleanser Fragrance-Free (250ml)',
        'Cetaphil',
        '{"skin_type": "sensitive", "fragrance_free": true, "volume_ml": 250}'::jsonb,
        'STFL JNTL SKN KLNSR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000005',
        '8901030891005',
        'Moisturizers & Sunscreens',
        'Minimalist SPF 50 PA++++ Multi-Vitamin Sunscreen (50g)',
        'Minimalist',
        '{"spf": 50, "pa_rating": "++++", "weight_g": 50}'::jsonb,
        'MNMLST SPF SNSKRN'
    ),
    (
        'dddddddd-0000-0000-0000-000000000006',
        '8901262010006',
        'Dairy & Milk',
        'Amul Taaza Toned Milk Tetra Pack (1 Litre)',
        'Amul',
        '{"fat_percent": 3.0, "packaging": "tetra", "volume_ml": 1000}'::jsonb,
        'AML TZ TND MLK'
    ),
    (
        'dddddddd-0000-0000-0000-000000000007',
        '8901262010007',
        'Dairy & Milk',
        'Amul Pasteurised Salted Butter (500g)',
        'Amul',
        '{"salted": true, "weight_g": 500}'::jsonb,
        'AML SLTD BTR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000008',
        '8901262010008',
        'Dairy & Milk',
        'Mother Dairy Classic Curd Pouch (400g)',
        'Mother Dairy',
        '{"fat_percent": 3.5, "weight_g": 400}'::jsonb,
        'MTR DR KLSK KRD'
    ),
    (
        'dddddddd-0000-0000-0000-000000000009',
        '8901262010009',
        'Dairy & Milk',
        'Epigamia Greek Yogurt Blueberry (90g)',
        'Epigamia',
        '{"flavor": "blueberry", "protein_g": 6.5, "weight_g": 90}'::jsonb,
        'EPGM GRK YGRT BLBR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000010',
        '8901491100010',
        'Chips & Namkeen',
        'Lays India Magic Masala Potato Chips (50g)',
        'Lays',
        '{"flavor": "magic masala", "weight_g": 50}'::jsonb,
        'LYS MJK MSL CHPS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000011',
        '8901491100011',
        'Chips & Namkeen',
        'Haldiram Aloo Bhujia Crispy Sev (400g)',
        'Haldiram',
        '{"spice_level": "medium", "weight_g": 400}'::jsonb,
        'HLDRM AL BJ SV'
    ),
    (
        'dddddddd-0000-0000-0000-000000000012',
        '8901491100012',
        'Biscuits & Cookies',
        'Britannia Good Day Cashew Cookies (200g)',
        'Britannia',
        '{"nuts": ["cashew"], "weight_g": 200}'::jsonb,
        'BRTN GD D KSH KKS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000013',
        '8901491100013',
        'Biscuits & Cookies',
        'Parle-G Original Gluco Biscuits Family Pack (800g)',
        'Parle',
        '{"pack_type": "family", "weight_g": 800}'::jsonb,
        'PRL J GLK BSKTS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000014',
        '8901058850014',
        'Instant Noodles & Pasta',
        'Maggi 2-Minute Masala Instant Noodles (Pack of 6, 420g)',
        'Maggi',
        '{"pack_size": 6, "flavor": "masala", "weight_g": 420}'::jsonb,
        'MG MNT MSL NDLS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000015',
        '8901058850015',
        'Instant Noodles & Pasta',
        'Barilla Penne Rigate Durum Wheat Pasta (500g)',
        'Barilla',
        '{"shape": "penne", "grain": "durum wheat", "weight_g": 500}'::jsonb,
        'BRL PN RGT PST'
    ),
    (
        'dddddddd-0000-0000-0000-000000000016',
        '8901725120016',
        'Staples & Grains',
        'Aashirvaad Shudh Chakki Whole Wheat Atta (5kg)',
        'Aashirvaad',
        '{"grain": "whole wheat", "weight_g": 5000}'::jsonb,
        'ASRVT SHD CHK AT'
    ),
    (
        'dddddddd-0000-0000-0000-000000000017',
        '8901725120017',
        'Staples & Grains',
        'Daawat Rozana Gold Basmati Rice (5kg)',
        'Daawat',
        '{"rice_type": "basmati", "aged_months": 12, "weight_g": 5000}'::jsonb,
        'DWT RZN GLD BSMT RS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000018',
        NULL,
        'Staples & Grains',
        'Loose Toor Dal Arhar Unpolished (1kg)',
        'Kirana Generic',
        '{"pulses": "toor", "unpolished": true, "weight_g": 1000}'::jsonb,
        'LS TR DL ARHR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000019',
        NULL,
        'Staples & Grains',
        'Loose Refined White Crystal Sugar (1kg)',
        'Kirana Generic',
        '{"granulation": "medium", "weight_g": 1000}'::jsonb,
        'LS RFD SGR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000020',
        '8901725120020',
        'Salt & Spices',
        'Tata Iodized Crystal Salt Pouch (1kg)',
        'Tata',
        '{"iodized": true, "weight_g": 1000}'::jsonb,
        'TT IDZD SLT'
    ),
    (
        'dddddddd-0000-0000-0000-000000000021',
        '8901725120021',
        'Salt & Spices',
        'MDH Deggi Mirch Chilli Powder (100g)',
        'MDH',
        '{"spice": "chilli", "weight_g": 100}'::jsonb,
        'MDH DG MRCH'
    ),
    (
        'dddddddd-0000-0000-0000-000000000022',
        '8901725120022',
        'Salt & Spices',
        'Everest Garam Masala Blend (100g)',
        'Everest',
        '{"spice": "garam masala", "weight_g": 100}'::jsonb,
        'EVRST GRM MSL'
    ),
    (
        'dddddddd-0000-0000-0000-000000000023',
        '8901725120023',
        'Oils & Ghee',
        'Fortune Sunlite Refined Sunflower Oil Pouch (1 Litre)',
        'Fortune',
        '{"oil_type": "sunflower", "volume_ml": 1000}'::jsonb,
        'FRTN SNLT SNFLR OL'
    ),
    (
        'dddddddd-0000-0000-0000-000000000024',
        '8901725120024',
        'Oils & Ghee',
        'Amul Pure Cow Ghee Tin (1 Litre)',
        'Amul',
        '{"source": "cow milk", "volume_ml": 1000}'::jsonb,
        'AML PR KW G'
    ),
    (
        'dddddddd-0000-0000-0000-000000000025',
        '8901725120025',
        'Oils & Ghee',
        'Borges Extra Virgin Olive Oil Glass Bottle (500ml)',
        'Borges',
        '{"grade": "extra virgin", "volume_ml": 500}'::jsonb,
        'BRJS EKSTR VRJN OLV OL'
    ),
    (
        'dddddddd-0000-0000-0000-000000000026',
        '8901030700026',
        'Tea & Coffee',
        'Tata Tea Gold Assam CTC Leaf Tea (500g)',
        'Tata Tea',
        '{"tea_type": "CTC", "weight_g": 500}'::jsonb,
        'TT T GLD ASM'
    ),
    (
        'dddddddd-0000-0000-0000-000000000027',
        '8901058000027',
        'Tea & Coffee',
        'Nescafe Classic Instant Coffee Jar (190g)',
        'Nescafe',
        '{"roast": "medium", "packaging": "glass jar", "weight_g": 190}'::jsonb,
        'NSKF KLSK KF'
    ),
    (
        'dddddddd-0000-0000-0000-000000000028',
        '8901764010028',
        'Cold Drinks & Juices',
        'Coca-Cola Zero Sugar Can (300ml)',
        'Coca-Cola',
        '{"sugar_free": true, "packaging": "can", "volume_ml": 300}'::jsonb,
        'KK KL ZRO SGR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000029',
        '8901764010029',
        'Cold Drinks & Juices',
        'Real Activ 100% Mixed Fruit Juice No Added Sugar (1 Litre)',
        'Real',
        '{"added_sugar": false, "volume_ml": 1000}'::jsonb,
        'RL AKTV MKSD FRT JS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000030',
        '8901764010030',
        'Cold Drinks & Juices',
        'Red Bull Energy Drink Can (250ml)',
        'Red Bull',
        '{"caffeinated": true, "volume_ml": 250}'::jsonb,
        'RD BL ENRJ DRNK'
    ),
    (
        'dddddddd-0000-0000-0000-000000000031',
        '8901764010031',
        'Cold Drinks & Juices',
        'Bisleri Mineral Water Bottle (1 Litre)',
        'Bisleri',
        '{"volume_ml": 1000, "packaging": "pet bottle"}'::jsonb,
        'BSLR MNRL WTR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000032',
        '8901425000032',
        'Bakery & Bread',
        'Harvest Gold 100% Atta Whole Wheat Bread (450g)',
        'Harvest Gold',
        '{"flour": "whole wheat", "weight_g": 450}'::jsonb,
        'HRVST GLD AT BRD'
    ),
    (
        'dddddddd-0000-0000-0000-000000000033',
        '8901425000033',
        'Bakery & Bread',
        'English Oven Burger Buns (Pack of 4, 200g)',
        'English Oven',
        '{"pack_size": 4, "weight_g": 200}'::jsonb,
        'NGLSH OVN BRGR BNS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000034',
        '8901030600034',
        'Bath & Body',
        'Dove Cream Beauty Bathing Bar (Pack of 3, 300g)',
        'Dove',
        '{"pack_size": 3, "weight_g": 300}'::jsonb,
        'DV KRM BT BR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000035',
        '8901030600035',
        'Hair Care',
        'Head & Shoulders Cool Menthol Anti-Dandruff Shampoo (340ml)',
        'Head & Shoulders',
        '{"benefit": "anti-dandruff", "volume_ml": 340}'::jsonb,
        'HD SHLDRS KL MNTL SHMP'
    ),
    (
        'dddddddd-0000-0000-0000-000000000036',
        '8901314010036',
        'Oral Care',
        'Colgate Strong Teeth Anticavity Toothpaste (200g)',
        'Colgate',
        '{"fluoride": true, "weight_g": 200}'::jsonb,
        'KLGT STRNG TT TPST'
    ),
    (
        'dddddddd-0000-0000-0000-000000000037',
        '8901314010037',
        'Oral Care',
        'Oral-B CrissCross Soft Bristle Toothbrush (Pack of 2)',
        'Oral-B',
        '{"bristle": "soft", "pack_size": 2}'::jsonb,
        'ORL B KRSKRS TBRSH'
    ),
    (
        'dddddddd-0000-0000-0000-000000000038',
        '8901030500038',
        'Home Cleaning',
        'Surf Excel Matic Front Load Liquid Detergent (2 Litre)',
        'Surf Excel',
        '{"machine_type": "front load", "volume_ml": 2000}'::jsonb,
        'SRF EKSL MTK FRNT LD'
    ),
    (
        'dddddddd-0000-0000-0000-000000000039',
        '8901030500039',
        'Home Cleaning',
        'Vim Dishwash Gel Lemon Bottle (750ml)',
        'Vim',
        '{"scent": "lemon", "volume_ml": 750}'::jsonb,
        'VM DSHWSH JL LMN'
    ),
    (
        'dddddddd-0000-0000-0000-000000000040',
        '8901396000040',
        'Home Cleaning',
        'Harpic Power Plus Disinfectant Toilet Cleaner (1 Litre)',
        'Harpic',
        '{"volume_ml": 1000, "variant": "original"}'::jsonb,
        'HRPK PWR PLS TLT KLNR'
    ),
    (
        'dddddddd-0000-0000-0000-000000000041',
        '8901396000041',
        'Home Cleaning',
        'Lizol Disinfectant Surface Cleaner Citrus (2 Litre)',
        'Lizol',
        '{"scent": "citrus", "volume_ml": 2000}'::jsonb,
        'LZL SRFS KLNR STRS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000042',
        '8901396000042',
        'Home Cleaning',
        'Dettol Antiseptic Disinfectant Liquid (550ml)',
        'Dettol',
        '{"antiseptic": true, "volume_ml": 550}'::jsonb,
        'DTL ANTSPTK LKD'
    ),
    (
        'dddddddd-0000-0000-0000-000000000043',
        '8904012300043',
        'Disposable Cups & Glasses',
        'EcoServe Biodegradable Sugarcane Bagasse Plates 9-inch (Pack of 25)',
        'EcoServe',
        '{"material": "bagasse", "diameter_inch": 9, "pack_size": 25}'::jsonb,
        'EKSRF BDSPL SGRKN PLTS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000044',
        '8904012300044',
        'Tissue Napkins',
        'Origami 3-Ply Soft Facial Tissue Box (100 Pulls)',
        'Origami',
        '{"ply": 3, "pulls": 100}'::jsonb,
        'ORGM PL FSL TX'
    ),
    (
        'dddddddd-0000-0000-0000-000000000045',
        '8901725000045',
        'Baby Care',
        'Pampers Active Baby Taped Diapers Size M (Pack of 54)',
        'Pampers',
        '{"size": "M", "pack_size": 54}'::jsonb,
        'PMPRS AKTV BB DPRS'
    ),
    (
        'dddddddd-0000-0000-0000-000000000046',
        '8901058000046',
        'Baby Care',
        'Cerelac Wheat Apple Infant Cereal Stage 1 (300g)',
        'Nestle',
        '{"stage": 1, "flavor": "wheat apple", "weight_g": 300}'::jsonb,
        'SRLK WT APL'
    ),
    (
        'dddddddd-0000-0000-0000-000000000047',
        '8906002000047',
        'Pet Care',
        'Pedigree Adult Dry Dog Food Chicken & Vegetables (3kg)',
        'Pedigree',
        '{"pet": "dog", "life_stage": "adult", "weight_g": 3000}'::jsonb,
        'PDGR ADLT DG FD'
    ),
    (
        'dddddddd-0000-0000-0000-000000000048',
        '8904109000048',
        'Chocolates & Confectionery',
        'Cadbury Dairy Milk Silk Roast Almond Bar (143g)',
        'Cadbury',
        '{"nuts": ["almond"], "weight_g": 143}'::jsonb,
        'KDBR DR MLK SLK ALMND'
    ),
    (
        'dddddddd-0000-0000-0000-000000000049',
        '8901885000049',
        'Stationery & Party',
        'Classmate Long Notebook Single Line 172 Pages (Pack of 6)',
        'Classmate',
        '{"pages": 172, "ruling": "single line", "pack_size": 6}'::jsonb,
        'KLSMT LNG NTBK'
    ),
    (
        'dddddddd-0000-0000-0000-000000000050',
        '8901234000050',
        'OTC & First Aid',
        'Hansaplast Washproof Adhesive Bandages (Pack of 20)',
        'Hansaplast',
        '{"waterproof": true, "pack_size": 20}'::jsonb,
        'HNSPLST BNDJS'
    );

-- 4. Live Store Inventory (55 rows, consistent with ACTIVE stock_reservations below)
INSERT INTO store_inventory (
        store_id,
        product_id,
        total_physical_qty,
        reserved_qty,
        active_lockers_count,
        confidence_score,
        last_restocked_at
    )
VALUES (
        '11111111-1111-1111-1111-111111111111',
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        10,
        2,
        1,
        1.00,
        NOW() - INTERVAL '2 hours'
    ),
    (
        '11111111-1111-1111-1111-111111111111',
        'cccccccc-cccc-cccc-cccc-cccccccccccc',
        12,
        1,
        1,
        1.00,
        NOW() - INTERVAL '3 hours'
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
        15,
        3,
        1,
        0.88,
        NOW() - INTERVAL '5 hours'
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'cccccccc-cccc-cccc-cccc-cccccccccccc',
        8,
        2,
        1,
        0.85,
        NOW() - INTERVAL '6 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000003',
        'dddddddd-0000-0000-0000-000000000006',
        24,
        2,
        1,
        0.90,
        NOW() - INTERVAL '1 hour'
    ),
    (
        '11111111-1111-1111-1111-000000000003',
        'dddddddd-0000-0000-0000-000000000007',
        0,
        0,
        0,
        0.95,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000004',
        'dddddddd-0000-0000-0000-000000000004',
        9,
        1,
        1,
        1.00,
        NOW() - INTERVAL '4 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000004',
        'dddddddd-0000-0000-0000-000000000005',
        14,
        1,
        1,
        1.00,
        NOW() - INTERVAL '4 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000005',
        'dddddddd-0000-0000-0000-000000000014',
        30,
        4,
        1,
        0.82,
        NOW() - INTERVAL '8 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000006',
        'dddddddd-0000-0000-0000-000000000016',
        18,
        1,
        1,
        1.00,
        NOW() - INTERVAL '10 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000007',
        'dddddddd-0000-0000-0000-000000000018',
        20,
        2,
        1,
        0.78,
        NOW() - INTERVAL '12 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000009',
        'dddddddd-0000-0000-0000-000000000028',
        48,
        2,
        1,
        1.00,
        NOW() - INTERVAL '2 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000009',
        'dddddddd-0000-0000-0000-000000000030',
        36,
        3,
        1,
        1.00,
        NOW() - INTERVAL '2 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000010',
        'dddddddd-0000-0000-0000-000000000025',
        11,
        1,
        1,
        1.00,
        NOW() - INTERVAL '7 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000011',
        'dddddddd-0000-0000-0000-000000000020',
        25,
        2,
        1,
        0.86,
        NOW() - INTERVAL '9 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000012',
        'dddddddd-0000-0000-0000-000000000009',
        16,
        2,
        1,
        1.00,
        NOW() - INTERVAL '3 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000013',
        'dddddddd-0000-0000-0000-000000000011',
        22,
        1,
        1,
        0.84,
        NOW() - INTERVAL '11 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000014',
        'dddddddd-0000-0000-0000-000000000038',
        13,
        1,
        1,
        1.00,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000015',
        'dddddddd-0000-0000-0000-000000000021',
        40,
        0,
        0,
        0.89,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000017',
        'dddddddd-0000-0000-0000-000000000010',
        60,
        0,
        0,
        1.00,
        NOW() - INTERVAL '5 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000018',
        'dddddddd-0000-0000-0000-000000000019',
        35,
        0,
        0,
        0.80,
        NOW() - INTERVAL '2 days'
    ),
    (
        '11111111-1111-1111-1111-000000000019',
        'dddddddd-0000-0000-0000-000000000023',
        19,
        0,
        0,
        1.00,
        NOW() - INTERVAL '14 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000020',
        'dddddddd-0000-0000-0000-000000000032',
        14,
        0,
        0,
        0.87,
        NOW() - INTERVAL '4 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000021',
        'dddddddd-0000-0000-0000-000000000013',
        28,
        0,
        0,
        0.81,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000022',
        'dddddddd-0000-0000-0000-000000000024',
        12,
        0,
        0,
        1.00,
        NOW() - INTERVAL '6 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000023',
        'dddddddd-0000-0000-0000-000000000026',
        20,
        0,
        0,
        0.83,
        NOW() - INTERVAL '2 days'
    ),
    (
        '11111111-1111-1111-1111-000000000024',
        'dddddddd-0000-0000-0000-000000000015',
        16,
        0,
        0,
        1.00,
        NOW() - INTERVAL '18 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000025',
        'dddddddd-0000-0000-0000-000000000027',
        22,
        0,
        0,
        1.00,
        NOW() - INTERVAL '8 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000026',
        'dddddddd-0000-0000-0000-000000000031',
        120,
        0,
        0,
        0.91,
        NOW() - INTERVAL '3 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000027',
        'dddddddd-0000-0000-0000-000000000034',
        18,
        0,
        0,
        1.00,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000029',
        'dddddddd-0000-0000-0000-000000000045',
        8,
        0,
        0,
        1.00,
        NOW() - INTERVAL '9 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000030',
        'dddddddd-0000-0000-0000-000000000022',
        33,
        0,
        0,
        0.85,
        NOW() - INTERVAL '3 days'
    ),
    (
        '11111111-1111-1111-1111-000000000031',
        'dddddddd-0000-0000-0000-000000000036',
        40,
        0,
        0,
        1.00,
        NOW() - INTERVAL '15 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000032',
        'dddddddd-0000-0000-0000-000000000049',
        15,
        0,
        0,
        0.79,
        NOW() - INTERVAL '2 days'
    ),
    (
        '11111111-1111-1111-1111-000000000033',
        'dddddddd-0000-0000-0000-000000000048',
        26,
        0,
        0,
        1.00,
        NOW() - INTERVAL '5 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000034',
        'dddddddd-0000-0000-0000-000000000039',
        17,
        0,
        0,
        0.88,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000035',
        'dddddddd-0000-0000-0000-000000000040',
        21,
        0,
        0,
        1.00,
        NOW() - INTERVAL '12 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000036',
        'dddddddd-0000-0000-0000-000000000017',
        10,
        0,
        0,
        0.86,
        NOW() - INTERVAL '2 days'
    ),
    (
        '11111111-1111-1111-1111-000000000037',
        'dddddddd-0000-0000-0000-000000000029',
        19,
        0,
        0,
        1.00,
        NOW() - INTERVAL '7 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000038',
        'dddddddd-0000-0000-0000-000000000042',
        0,
        0,
        0,
        0.75,
        NOW() - INTERVAL '4 days'
    ),
    (
        '11111111-1111-1111-1111-000000000039',
        'dddddddd-0000-0000-0000-000000000041',
        14,
        0,
        0,
        1.00,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000040',
        'dddddddd-0000-0000-0000-000000000035',
        11,
        0,
        0,
        0.84,
        NOW() - INTERVAL '20 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000041',
        'dddddddd-0000-0000-0000-000000000043',
        20,
        0,
        0,
        1.00,
        NOW() - INTERVAL '10 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000042',
        'dddddddd-0000-0000-0000-000000000008',
        30,
        0,
        0,
        0.90,
        NOW() - INTERVAL '3 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000044',
        'dddddddd-0000-0000-0000-000000000044',
        18,
        0,
        0,
        1.00,
        NOW() - INTERVAL '16 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000045',
        'dddddddd-0000-0000-0000-000000000033',
        9,
        0,
        0,
        0.82,
        NOW() - INTERVAL '5 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000046',
        'dddddddd-0000-0000-0000-000000000047',
        7,
        0,
        0,
        1.00,
        NOW() - INTERVAL '2 days'
    ),
    (
        '11111111-1111-1111-1111-000000000047',
        'dddddddd-0000-0000-0000-000000000012',
        27,
        0,
        0,
        0.88,
        NOW() - INTERVAL '1 day'
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'dddddddd-0000-0000-0000-000000000037',
        32,
        0,
        0,
        0.85,
        NOW() - INTERVAL '19 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000049',
        'dddddddd-0000-0000-0000-000000000046',
        12,
        0,
        0,
        1.00,
        NOW() - INTERVAL '11 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000050',
        'dddddddd-0000-0000-0000-000000000050',
        25,
        0,
        0,
        1.00,
        NOW() - INTERVAL '6 hours'
    ),
    (
        '11111111-1111-1111-1111-111111111111',
        'dddddddd-0000-0000-0000-000000000005',
        6,
        0,
        0,
        1.00,
        NOW() - INTERVAL '8 hours'
    ),
    (
        '11111111-1111-1111-1111-111111111111',
        'dddddddd-0000-0000-0000-000000000028',
        42,
        0,
        0,
        1.00,
        NOW() - INTERVAL '2 hours'
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'dddddddd-0000-0000-0000-000000000014',
        19,
        0,
        0,
        0.87,
        NOW() - INTERVAL '7 hours'
    ),
    (
        '11111111-1111-1111-1111-000000000004',
        'dddddddd-0000-0000-0000-000000000007',
        0,
        0,
        0,
        1.00,
        NOW() - INTERVAL '1 day'
    );

-- 5. Stock Reservations (50 rows across ACTIVE, FULFILLED, EXPIRED, CANCELLED)
INSERT INTO stock_reservations (
        store_id,
        product_id,
        user_id,
        locked_qty,
        pickup_pin,
        STATUS,
        expires_at,
        created_at
    )
VALUES (
        '11111111-1111-1111-1111-111111111111',
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        'c0000000-0000-0000-0000-000000000001',
        2,
        '4821',
        'ACTIVE',
        NOW() + INTERVAL '12 minutes',
        NOW() - INTERVAL '3 minutes'
    ),
    (
        '11111111-1111-1111-1111-111111111111',
        'cccccccc-cccc-cccc-cccc-cccccccccccc',
        'c0000000-0000-0000-0000-000000000002',
        1,
        '1934',
        'ACTIVE',
        NOW() + INTERVAL '10 minutes',
        NOW() - INTERVAL '5 minutes'
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
        'c0000000-0000-0000-0000-000000000003',
        3,
        '7720',
        'ACTIVE',
        NOW() + INTERVAL '14 minutes',
        NOW() - INTERVAL '1 minute'
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'cccccccc-cccc-cccc-cccc-cccccccccccc',
        'c0000000-0000-0000-0000-000000000004',
        2,
        '6052',
        'ACTIVE',
        NOW() + INTERVAL '9 minutes',
        NOW() - INTERVAL '6 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000003',
        'dddddddd-0000-0000-0000-000000000006',
        'c0000000-0000-0000-0000-000000000005',
        2,
        '3189',
        'ACTIVE',
        NOW() + INTERVAL '11 minutes',
        NOW() - INTERVAL '4 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000004',
        'dddddddd-0000-0000-0000-000000000004',
        'c0000000-0000-0000-0000-000000000006',
        1,
        '8403',
        'ACTIVE',
        NOW() + INTERVAL '13 minutes',
        NOW() - INTERVAL '2 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000004',
        'dddddddd-0000-0000-0000-000000000005',
        'c0000000-0000-0000-0000-000000000007',
        1,
        '5517',
        'ACTIVE',
        NOW() + INTERVAL '8 minutes',
        NOW() - INTERVAL '7 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000005',
        'dddddddd-0000-0000-0000-000000000014',
        'c0000000-0000-0000-0000-000000000008',
        4,
        '9240',
        'ACTIVE',
        NOW() + INTERVAL '7 minutes',
        NOW() - INTERVAL '8 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000006',
        'dddddddd-0000-0000-0000-000000000016',
        'c0000000-0000-0000-0000-000000000009',
        1,
        '2048',
        'ACTIVE',
        NOW() + INTERVAL '12 minutes',
        NOW() - INTERVAL '3 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000007',
        'dddddddd-0000-0000-0000-000000000018',
        'c0000000-0000-0000-0000-000000000010',
        2,
        '6391',
        'ACTIVE',
        NOW() + INTERVAL '6 minutes',
        NOW() - INTERVAL '9 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000009',
        'dddddddd-0000-0000-0000-000000000028',
        'c0000000-0000-0000-0000-000000000011',
        2,
        '1175',
        'ACTIVE',
        NOW() + INTERVAL '14 minutes',
        NOW() - INTERVAL '1 minute'
    ),
    (
        '11111111-1111-1111-1111-000000000009',
        'dddddddd-0000-0000-0000-000000000030',
        'c0000000-0000-0000-0000-000000000012',
        3,
        '7842',
        'ACTIVE',
        NOW() + INTERVAL '5 minutes',
        NOW() - INTERVAL '10 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000010',
        'dddddddd-0000-0000-0000-000000000025',
        'c0000000-0000-0000-0000-000000000013',
        1,
        '0492',
        'ACTIVE',
        NOW() + INTERVAL '11 minutes',
        NOW() - INTERVAL '4 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000011',
        'dddddddd-0000-0000-0000-000000000020',
        'c0000000-0000-0000-0000-000000000014',
        2,
        '3568',
        'ACTIVE',
        NOW() + INTERVAL '9 minutes',
        NOW() - INTERVAL '6 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000012',
        'dddddddd-0000-0000-0000-000000000009',
        'c0000000-0000-0000-0000-000000000015',
        2,
        '8824',
        'ACTIVE',
        NOW() + INTERVAL '13 minutes',
        NOW() - INTERVAL '2 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000013',
        'dddddddd-0000-0000-0000-000000000011',
        'c0000000-0000-0000-0000-000000000016',
        1,
        '4109',
        'ACTIVE',
        NOW() + INTERVAL '10 minutes',
        NOW() - INTERVAL '5 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000014',
        'dddddddd-0000-0000-0000-000000000038',
        'c0000000-0000-0000-0000-000000000017',
        1,
        '9630',
        'ACTIVE',
        NOW() + INTERVAL '4 minutes',
        NOW() - INTERVAL '11 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000015',
        'dddddddd-0000-0000-0000-000000000021',
        'c0000000-0000-0000-0000-000000000018',
        2,
        '2741',
        'FULFILLED',
        NOW() - INTERVAL '1 hour',
        NOW() - INTERVAL '75 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000017',
        'dddddddd-0000-0000-0000-000000000010',
        'c0000000-0000-0000-0000-000000000019',
        3,
        '5294',
        'FULFILLED',
        NOW() - INTERVAL '2 hours',
        NOW() - INTERVAL '135 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000018',
        'dddddddd-0000-0000-0000-000000000019',
        'c0000000-0000-0000-0000-000000000020',
        2,
        '6183',
        'FULFILLED',
        NOW() - INTERVAL '3 hours',
        NOW() - INTERVAL '195 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000019',
        'dddddddd-0000-0000-0000-000000000023',
        'c0000000-0000-0000-0000-000000000021',
        1,
        '7405',
        'FULFILLED',
        NOW() - INTERVAL '4 hours',
        NOW() - INTERVAL '255 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000020',
        'dddddddd-0000-0000-0000-000000000032',
        'c0000000-0000-0000-0000-000000000022',
        2,
        '8516',
        'FULFILLED',
        NOW() - INTERVAL '5 hours',
        NOW() - INTERVAL '315 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000021',
        'dddddddd-0000-0000-0000-000000000013',
        'c0000000-0000-0000-0000-000000000023',
        1,
        '9627',
        'FULFILLED',
        NOW() - INTERVAL '6 hours',
        NOW() - INTERVAL '375 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000022',
        'dddddddd-0000-0000-0000-000000000024',
        'c0000000-0000-0000-0000-000000000024',
        1,
        '1357',
        'FULFILLED',
        NOW() - INTERVAL '7 hours',
        NOW() - INTERVAL '435 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000023',
        'dddddddd-0000-0000-0000-000000000026',
        'c0000000-0000-0000-0000-000000000025',
        2,
        '2468',
        'FULFILLED',
        NOW() - INTERVAL '8 hours',
        NOW() - INTERVAL '495 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000024',
        'dddddddd-0000-0000-0000-000000000015',
        'c0000000-0000-0000-0000-000000000026',
        2,
        '3579',
        'FULFILLED',
        NOW() - INTERVAL '9 hours',
        NOW() - INTERVAL '555 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000025',
        'dddddddd-0000-0000-0000-000000000027',
        'c0000000-0000-0000-0000-000000000027',
        1,
        '4680',
        'FULFILLED',
        NOW() - INTERVAL '10 hours',
        NOW() - INTERVAL '615 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000026',
        'dddddddd-0000-0000-0000-000000000031',
        'c0000000-0000-0000-0000-000000000028',
        6,
        '5791',
        'FULFILLED',
        NOW() - INTERVAL '12 hours',
        NOW() - INTERVAL '735 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000027',
        'dddddddd-0000-0000-0000-000000000034',
        'c0000000-0000-0000-0000-000000000029',
        1,
        '6802',
        'FULFILLED',
        NOW() - INTERVAL '1 day',
        NOW() - INTERVAL '1455 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000029',
        'dddddddd-0000-0000-0000-000000000045',
        'c0000000-0000-0000-0000-000000000030',
        1,
        '7913',
        'FULFILLED',
        NOW() - INTERVAL '1 day',
        NOW() - INTERVAL '1460 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000030',
        'dddddddd-0000-0000-0000-000000000022',
        'c0000000-0000-0000-0000-000000000031',
        3,
        '8024',
        'FULFILLED',
        NOW() - INTERVAL '2 days',
        NOW() - INTERVAL '2895 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000031',
        'dddddddd-0000-0000-0000-000000000036',
        'c0000000-0000-0000-0000-000000000032',
        2,
        '9135',
        'FULFILLED',
        NOW() - INTERVAL '2 days',
        NOW() - INTERVAL '2900 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000032',
        'dddddddd-0000-0000-0000-000000000049',
        'c0000000-0000-0000-0000-000000000033',
        1,
        '0246',
        'EXPIRED',
        NOW() - INTERVAL '30 minutes',
        NOW() - INTERVAL '45 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000033',
        'dddddddd-0000-0000-0000-000000000048',
        'c0000000-0000-0000-0000-000000000034',
        2,
        '1368',
        'EXPIRED',
        NOW() - INTERVAL '1 hour',
        NOW() - INTERVAL '75 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000034',
        'dddddddd-0000-0000-0000-000000000039',
        'c0000000-0000-0000-0000-000000000035',
        1,
        '2479',
        'EXPIRED',
        NOW() - INTERVAL '3 hours',
        NOW() - INTERVAL '195 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000035',
        'dddddddd-0000-0000-0000-000000000040',
        'c0000000-0000-0000-0000-000000000036',
        2,
        '3580',
        'EXPIRED',
        NOW() - INTERVAL '5 hours',
        NOW() - INTERVAL '315 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000036',
        'dddddddd-0000-0000-0000-000000000017',
        'c0000000-0000-0000-0000-000000000037',
        1,
        '4691',
        'EXPIRED',
        NOW() - INTERVAL '8 hours',
        NOW() - INTERVAL '495 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000037',
        'dddddddd-0000-0000-0000-000000000029',
        'c0000000-0000-0000-0000-000000000038',
        2,
        '5702',
        'EXPIRED',
        NOW() - INTERVAL '12 hours',
        NOW() - INTERVAL '735 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000039',
        'dddddddd-0000-0000-0000-000000000041',
        'c0000000-0000-0000-0000-000000000039',
        1,
        '6813',
        'EXPIRED',
        NOW() - INTERVAL '1 day',
        NOW() - INTERVAL '1455 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000040',
        'dddddddd-0000-0000-0000-000000000035',
        'c0000000-0000-0000-0000-000000000040',
        1,
        '7924',
        'EXPIRED',
        NOW() - INTERVAL '2 days',
        NOW() - INTERVAL '2895 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000041',
        'dddddddd-0000-0000-0000-000000000043',
        'c0000000-0000-0000-0000-000000000041',
        2,
        '8035',
        'EXPIRED',
        NOW() - INTERVAL '3 days',
        NOW() - INTERVAL '4335 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000042',
        'dddddddd-0000-0000-0000-000000000008',
        'c0000000-0000-0000-0000-000000000042',
        3,
        '9146',
        'EXPIRED',
        NOW() - INTERVAL '4 days',
        NOW() - INTERVAL '5775 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000044',
        'dddddddd-0000-0000-0000-000000000044',
        'c0000000-0000-0000-0000-000000000043',
        2,
        '0357',
        'CANCELLED',
        NOW() - INTERVAL '2 hours',
        NOW() - INTERVAL '135 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000045',
        'dddddddd-0000-0000-0000-000000000033',
        'c0000000-0000-0000-0000-000000000044',
        1,
        '1468',
        'CANCELLED',
        NOW() - INTERVAL '4 hours',
        NOW() - INTERVAL '255 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000046',
        'dddddddd-0000-0000-0000-000000000047',
        'c0000000-0000-0000-0000-000000000045',
        1,
        '2579',
        'CANCELLED',
        NOW() - INTERVAL '6 hours',
        NOW() - INTERVAL '375 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000047',
        'dddddddd-0000-0000-0000-000000000012',
        'c0000000-0000-0000-0000-000000000046',
        4,
        '3680',
        'CANCELLED',
        NOW() - INTERVAL '12 hours',
        NOW() - INTERVAL '735 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'dddddddd-0000-0000-0000-000000000037',
        'c0000000-0000-0000-0000-000000000047',
        2,
        '4791',
        'CANCELLED',
        NOW() - INTERVAL '1 day',
        NOW() - INTERVAL '1455 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000049',
        'dddddddd-0000-0000-0000-000000000046',
        'c0000000-0000-0000-0000-000000000048',
        1,
        '5802',
        'CANCELLED',
        NOW() - INTERVAL '2 days',
        NOW() - INTERVAL '2895 minutes'
    ),
    (
        '11111111-1111-1111-1111-000000000050',
        'dddddddd-0000-0000-0000-000000000050',
        'c0000000-0000-0000-0000-000000000049',
        2,
        '6913',
        'CANCELLED',
        NOW() - INTERVAL '3 days',
        NOW() - INTERVAL '4335 minutes'
    ),
    (
        '11111111-1111-1111-1111-111111111111',
        'dddddddd-0000-0000-0000-000000000005',
        'c0000000-0000-0000-0000-000000000050',
        1,
        '7024',
        'CANCELLED',
        NOW() - INTERVAL '5 days',
        NOW() - INTERVAL '7215 minutes'
    );

-- 6a. Shop OCR Corrections (50 rows)
INSERT INTO shop_ocr_corrections (store_id, raw_ocr_norm, product_id, hit_count)
VALUES (
        '22222222-2222-2222-2222-222222222222',
        'ecosrv plstc gls 50p',
        'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
        18
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'softtch 2p npkn 100',
        'cccccccc-cccc-cccc-cccc-cccccccccccc',
        24
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'magi msl 6pk',
        'dddddddd-0000-0000-0000-000000000014',
        42
    ),
    (
        '11111111-1111-1111-1111-000000000003',
        'aml tza 1l ttra',
        'dddddddd-0000-0000-0000-000000000006',
        37
    ),
    (
        '11111111-1111-1111-1111-000000000003',
        'aml btr 500gm sltd',
        'dddddddd-0000-0000-0000-000000000007',
        15
    ),
    (
        '11111111-1111-1111-1111-000000000005',
        'mgi msl ndl 420g',
        'dddddddd-0000-0000-0000-000000000014',
        29
    ),
    (
        '11111111-1111-1111-1111-000000000005',
        'ashrvd shd ata 5kg',
        'dddddddd-0000-0000-0000-000000000016',
        19
    ),
    (
        '11111111-1111-1111-1111-000000000007',
        'tr dl ls 1kg',
        'dddddddd-0000-0000-0000-000000000018',
        31
    ),
    (
        '11111111-1111-1111-1111-000000000007',
        'sgr wht 1kg loose',
        'dddddddd-0000-0000-0000-000000000019',
        22
    ),
    (
        '11111111-1111-1111-1111-000000000008',
        'tt iod slt 1kg',
        'dddddddd-0000-0000-0000-000000000020',
        11
    ),
    (
        '11111111-1111-1111-1111-000000000011',
        'tata namak 1kg pch',
        'dddddddd-0000-0000-0000-000000000020',
        44
    ),
    (
        '11111111-1111-1111-1111-000000000011',
        'frtn snflr oil 1ltr',
        'dddddddd-0000-0000-0000-000000000023',
        16
    ),
    (
        '11111111-1111-1111-1111-000000000013',
        'hldrm alu bhujiya 400',
        'dddddddd-0000-0000-0000-000000000011',
        27
    ),
    (
        '11111111-1111-1111-1111-000000000013',
        'lays mgc msl 50g',
        'dddddddd-0000-0000-0000-000000000010',
        33
    ),
    (
        '11111111-1111-1111-1111-000000000015',
        'mdh deggi mrch 100',
        'dddddddd-0000-0000-0000-000000000021',
        21
    ),
    (
        '11111111-1111-1111-1111-000000000015',
        'evrst grm msl 100g',
        'dddddddd-0000-0000-0000-000000000022',
        14
    ),
    (
        '11111111-1111-1111-1111-000000000018',
        'chns sgr ls 1kg',
        'dddddddd-0000-0000-0000-000000000019',
        12
    ),
    (
        '11111111-1111-1111-1111-000000000018',
        'dawat rzn bsmti 5kg',
        'dddddddd-0000-0000-0000-000000000017',
        9
    ),
    (
        '11111111-1111-1111-1111-000000000020',
        'hrvst gld ata brd',
        'dddddddd-0000-0000-0000-000000000032',
        26
    ),
    (
        '11111111-1111-1111-1111-000000000020',
        'mthr dry dahi 400',
        'dddddddd-0000-0000-0000-000000000008',
        19
    ),
    (
        '11111111-1111-1111-1111-000000000021',
        'prl g fmly 800g',
        'dddddddd-0000-0000-0000-000000000013',
        35
    ),
    (
        '11111111-1111-1111-1111-000000000021',
        'brtn gd dy cshw 200',
        'dddddddd-0000-0000-0000-000000000012',
        13
    ),
    (
        '11111111-1111-1111-1111-000000000023',
        'tt tea gld 500gm',
        'dddddddd-0000-0000-0000-000000000026',
        28
    ),
    (
        '11111111-1111-1111-1111-000000000023',
        'nscfe clsc 190g jr',
        'dddddddd-0000-0000-0000-000000000027',
        10
    ),
    (
        '11111111-1111-1111-1111-000000000026',
        'bslri wtr 1l btl',
        'dddddddd-0000-0000-0000-000000000031',
        49
    ),
    (
        '11111111-1111-1111-1111-000000000026',
        'coke zro can 300',
        'dddddddd-0000-0000-0000-000000000028',
        17
    ),
    (
        '11111111-1111-1111-1111-000000000028',
        'red bul 250ml cn',
        'dddddddd-0000-0000-0000-000000000030',
        8
    ),
    (
        '11111111-1111-1111-1111-000000000030',
        'evrst grm msl 100',
        'dddddddd-0000-0000-0000-000000000022',
        20
    ),
    (
        '11111111-1111-1111-1111-000000000030',
        'aml cw ghee 1ltr',
        'dddddddd-0000-0000-0000-000000000024',
        14
    ),
    (
        '11111111-1111-1111-1111-000000000032',
        'clsmte ntbk 172p 6pk',
        'dddddddd-0000-0000-0000-000000000049',
        15
    ),
    (
        '11111111-1111-1111-1111-000000000032',
        'clgt strng tth 200g',
        'dddddddd-0000-0000-0000-000000000036',
        23
    ),
    (
        '11111111-1111-1111-1111-000000000034',
        'vim gel lmn 750ml',
        'dddddddd-0000-0000-0000-000000000039',
        31
    ),
    (
        '11111111-1111-1111-1111-000000000034',
        'srf xcl mtk fl 2l',
        'dddddddd-0000-0000-0000-000000000038',
        12
    ),
    (
        '11111111-1111-1111-1111-000000000036',
        'dawat rzn gld 5kg',
        'dddddddd-0000-0000-0000-000000000017',
        25
    ),
    (
        '11111111-1111-1111-1111-000000000036',
        'hrpk pwr pls 1l',
        'dddddddd-0000-0000-0000-000000000040',
        18
    ),
    (
        '11111111-1111-1111-1111-000000000038',
        'dttl antsp 550ml',
        'dddddddd-0000-0000-0000-000000000042',
        11
    ),
    (
        '11111111-1111-1111-1111-000000000038',
        'hnsplst wshprf 20s',
        'dddddddd-0000-0000-0000-000000000050',
        7
    ),
    (
        '11111111-1111-1111-1111-000000000040',
        'h&s cool mntl 340ml',
        'dddddddd-0000-0000-0000-000000000035',
        16
    ),
    (
        '11111111-1111-1111-1111-000000000040',
        'dve crm bar 3pk',
        'dddddddd-0000-0000-0000-000000000034',
        22
    ),
    (
        '11111111-1111-1111-1111-000000000042',
        'mthr dry curd 400g',
        'dddddddd-0000-0000-0000-000000000008',
        30
    ),
    (
        '11111111-1111-1111-1111-000000000042',
        'epgm grk ygrt blbry',
        'dddddddd-0000-0000-0000-000000000009',
        6
    ),
    (
        '11111111-1111-1111-1111-000000000045',
        'eng oven brgr bun 4p',
        'dddddddd-0000-0000-0000-000000000033',
        13
    ),
    (
        '11111111-1111-1111-1111-000000000045',
        'real actv mxd frt 1l',
        'dddddddd-0000-0000-0000-000000000029',
        9
    ),
    (
        '11111111-1111-1111-1111-000000000047',
        'brtn gooday cshw 200',
        'dddddddd-0000-0000-0000-000000000012',
        19
    ),
    (
        '11111111-1111-1111-1111-000000000047',
        'cdb slk rst almd 143',
        'dddddddd-0000-0000-0000-000000000048',
        14
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'orl b crscrs sft 2pk',
        'dddddddd-0000-0000-0000-000000000037',
        11
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'drmpr slslk fw 100ml',
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        5
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'origmi 3p fcl tis 100',
        'dddddddd-0000-0000-0000-000000000044',
        8
    ),
    (
        '11111111-1111-1111-1111-000000000048',
        'ekosrv bgse plt 9in',
        'dddddddd-0000-0000-0000-000000000043',
        10
    ),
    (
        '22222222-2222-2222-2222-222222222222',
        'ctphl gntl klnsr 250',
        'dddddddd-0000-0000-0000-000000000004',
        4
    );

-- 6b. Unmet Search Logs (50 rows)
INSERT INTO unmet_search_logs (
        geohash_prefix,
        query_text,
        requested_qty,
        max_found_qty,
        session_id,
        created_at
    )
VALUES (
        'ttnfv',
        'oat milk unsweetened barista',
        2,
        0,
        'sess-0001',
        NOW() - INTERVAL '48 hours'
    ),
    (
        'ttnfv',
        'salicylic acid 2% serum',
        1,
        0,
        'sess-0002',
        NOW() - INTERVAL '47 hours'
    ),
    (
        'ttnfv',
        'sugar free dark chocolate 70%',
        3,
        1,
        'sess-0003',
        NOW() - INTERVAL '46 hours'
    ),
    (
        'ttnfv',
        'disposable wooden forks pack 50',
        2,
        0,
        'sess-0004',
        NOW() - INTERVAL '45 hours'
    ),
    (
        'ttnfz',
        'gluten free multigrain atta',
        1,
        0,
        'sess-0005',
        NOW() - INTERVAL '44 hours'
    ),
    (
        'ttnfz',
        'lactose free toned milk',
        4,
        0,
        'sess-0006',
        NOW() - INTERVAL '43 hours'
    ),
    (
        'ttnfz',
        'kombucha ginger lemon 250ml',
        6,
        2,
        'sess-0007',
        NOW() - INTERVAL '42 hours'
    ),
    (
        'ttnfz',
        'air fryer parchment paper liners',
        2,
        0,
        'sess-0008',
        NOW() - INTERVAL '41 hours'
    ),
    (
        'ttnfy',
        'keto almond flour 500g',
        1,
        0,
        'sess-0009',
        NOW() - INTERVAL '40 hours'
    ),
    (
        'ttnfy',
        'electrolyte ORS powder orange',
        10,
        4,
        'sess-0010',
        NOW() - INTERVAL '39 hours'
    ),
    (
        'ttnfy',
        'matcha green tea powder ceremonial',
        1,
        0,
        'sess-0011',
        NOW() - INTERVAL '38 hours'
    ),
    (
        'ttnfy',
        'sourdough multiseed bread loaf',
        2,
        0,
        'sess-0012',
        NOW() - INTERVAL '37 hours'
    ),
    (
        'ttngj',
        'baby wipes fragrance free 80',
        3,
        1,
        'sess-0013',
        NOW() - INTERVAL '36 hours'
    ),
    (
        'ttngj',
        'stainless steel scrubber pack 6',
        2,
        0,
        'sess-0014',
        NOW() - INTERVAL '35 hours'
    ),
    (
        'ttngj',
        'korean buldak ramen 2x spicy',
        5,
        2,
        'sess-0015',
        NOW() - INTERVAL '34 hours'
    ),
    (
        'ttngj',
        'cold brew coffee concentrate',
        1,
        0,
        'sess-0016',
        NOW() - INTERVAL '33 hours'
    ),
    (
        'ttngp',
        'protein bar 20g chocolate peanut',
        4,
        0,
        'sess-0017',
        NOW() - INTERVAL '32 hours'
    ),
    (
        'ttngp',
        'niacinamide 10% zinc serum',
        1,
        0,
        'sess-0018',
        NOW() - INTERVAL '31 hours'
    ),
    (
        'ttngp',
        'cat litter clumping lavender 5kg',
        1,
        0,
        'sess-0019',
        NOW() - INTERVAL '30 hours'
    ),
    (
        'ttngp',
        'biryani basmati rice 10kg',
        2,
        0,
        'sess-0020',
        NOW() - INTERVAL '29 hours'
    ),
    (
        'tdr1y',
        'filter coffee chicory blend 200g',
        2,
        0,
        'sess-0021',
        NOW() - INTERVAL '28 hours'
    ),
    (
        'tdr1y',
        'idli dosa batter fresh 1kg',
        3,
        1,
        'sess-0022',
        NOW() - INTERVAL '27 hours'
    ),
    (
        'tdr1y',
        'cold pressed coconut oil 1l',
        2,
        0,
        'sess-0023',
        NOW() - INTERVAL '26 hours'
    ),
    (
        'tdr1y',
        'avocado hass ripe pack of 2',
        2,
        0,
        'sess-0024',
        NOW() - INTERVAL '25 hours'
    ),
    (
        'tdr1z',
        'tofu extra firm 200g',
        3,
        0,
        'sess-0025',
        NOW() - INTERVAL '24 hours'
    ),
    (
        'tdr1z',
        'chipotle mayo squeeze bottle',
        1,
        0,
        'sess-0026',
        NOW() - INTERVAL '23 hours'
    ),
    (
        'tdr1z',
        'AA alkaline batteries pack 8',
        2,
        1,
        'sess-0027',
        NOW() - INTERVAL '22 hours'
    ),
    (
        'tdr1z',
        'AAA rechargeable batteries',
        1,
        0,
        'sess-0028',
        NOW() - INTERVAL '21 hours'
    ),
    (
        'tdr1w',
        'mosquito repellent liquid refill',
        4,
        2,
        'sess-0029',
        NOW() - INTERVAL '20 hours'
    ),
    (
        'tdr1w',
        'brown eggs free range pack 12',
        2,
        0,
        'sess-0030',
        NOW() - INTERVAL '19 hours'
    ),
    (
        'te7u5',
        'kokum syrup concentrate 500ml',
        1,
        0,
        'sess-0031',
        NOW() - INTERVAL '18 hours'
    ),
    (
        'te7u5',
        'jaggery powder organic 1kg',
        3,
        1,
        'sess-0032',
        NOW() - INTERVAL '17 hours'
    ),
    (
        'te7u5',
        'sparkling mineral water glass bottle',
        6,
        0,
        'sess-0033',
        NOW() - INTERVAL '16 hours'
    ),
    (
        'te7u5',
        'dishwash tablets dishwasher 30s',
        1,
        0,
        'sess-0034',
        NOW() - INTERVAL '15 hours'
    ),
    (
        'te7u4',
        'aluminum foil heavy duty 72m',
        2,
        0,
        'sess-0035',
        NOW() - INTERVAL '14 hours'
    ),
    (
        'te7u4',
        'cling wrap food grade 30m',
        2,
        0,
        'sess-0036',
        NOW() - INTERVAL '13 hours'
    ),
    (
        'te7u4',
        'pesto basil jar 190g',
        1,
        0,
        'sess-0037',
        NOW() - INTERVAL '12 hours'
    ),
    (
        'te7u4',
        'cheddar cheese block 200g',
        2,
        1,
        'sess-0038',
        NOW() - INTERVAL '11 hours'
    ),
    (
        'te7g3',
        'whey protein isolate sachet',
        5,
        0,
        'sess-0039',
        NOW() - INTERVAL '10 hours'
    ),
    (
        'te7g3',
        'sunscreen gel matte spf 50',
        2,
        1,
        'sess-0040',
        NOW() - INTERVAL '9 hours'
    ),
    (
        'te7g3',
        'kashmiri saffron 1g',
        1,
        0,
        'sess-0041',
        NOW() - INTERVAL '8 hours'
    ),
    (
        'te7g3',
        'black pepper whole peppercorns 100g',
        2,
        0,
        'sess-0042',
        NOW() - INTERVAL '7 hours'
    ),
    (
        'ttnfv',
        'party paper cups 250ml pack 100',
        3,
        0,
        'sess-0043',
        NOW() - INTERVAL '6 hours'
    ),
    (
        'ttnfv',
        'usb c fast charging cable 1m',
        1,
        0,
        'sess-0044',
        NOW() - INTERVAL '5 hours'
    ),
    (
        'ttnfz',
        'ice cubes bag 1kg',
        4,
        0,
        'sess-0045',
        NOW() - INTERVAL '4 hours'
    ),
    (
        'ts5e2',
        'mustard oil kachi ghani 2l',
        2,
        0,
        'sess-0046',
        NOW() - INTERVAL '3 hours'
    ),
    (
        'ts5e2',
        'gobindobhog rice 2kg',
        1,
        0,
        'sess-0047',
        NOW() - INTERVAL '2 hours'
    ),
    (
        'tf34c',
        'gongura pickle jar 300g',
        1,
        0,
        'sess-0048',
        NOW() - INTERVAL '90 minutes'
    ),
    (
        'tf34c',
        'pesarattu batter 500g',
        2,
        0,
        'sess-0049',
        NOW() - INTERVAL '45 minutes'
    ),
    (
        'tf1p2',
        'filter coffee decoction bottle 200ml',
        2,
        0,
        'sess-0050',
        NOW() - INTERVAL '15 minutes'
    );