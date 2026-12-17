-- Input of the BigCommerce package: nine flat tables, filled from the
-- BigCommerce REST API by any loader (the recipe in README.md does it with
-- GET requests only). The columns the package reads; any transport may
-- deliver more columns, it must deliver these. The comment on each names
-- the API field it comes from: V2 for orders, order products, shipping
-- addresses and coupons (https://developer.bigcommerce.com/docs/rest-management/orders),
-- V3 for refunds (https://developer.bigcommerce.com/docs/rest-management/order-refunds)
-- and the catalog (https://developer.bigcommerce.com/docs/rest-catalog).
--
-- Ids are the API's numbers. Amounts are as the API returns them, in the
-- currency the customer paid in (orders.default_currency_code): the package
-- converts them to the store's currency. Times are UTC: the V2 API sends
-- them as "Wed, 16 Dec 2026 20:45:50 +0000", the V3 API as ISO 8601.
-- Both include an offset, which the loader applies.
--
-- The tables are a log of versions. A loader appends what the API returns:
-- each load of the orders modified since the last one (V2 `min_date_modified`)
-- adds the whole order again, its products, addresses and coupons included,
-- and its refunds. Delivering the same version twice is harmless; the
-- package reads the latest version of each order (by date_modified, and of
-- two loads of the same version the later by loaded_at). The rows that come
-- with an order (products, addresses, coupons) have no time of their own, so
-- each carries its order's date_modified (order_date_modified), and the
-- package takes the rows of the latest version of the order.
--
-- date_modified has whole seconds, so two loads can deliver different
-- versions with the same date_modified: loaded_at breaks the tie, the later
-- load wins. ClickHouse fills it at insert time, so a loader that names its
-- columns need not send it; the tables are separate inserts, so an order and
-- its products get different loaded_at. The package therefore takes the rows
-- with the order's latest order_date_modified and of each row its latest
-- load, never rows whose loaded_at equals the order's.
-- An incremental build rereads what was loaded since its last run by
-- loaded_at, so rows may arrive in any order of date_modified (a loader
-- catching up, a backfill); a loader that sends loaded_at must send the
-- time of the insert, not an older one.
--
-- The tables keep every version, and the package does not depend on the
-- engine. A deployment may collapse old versions to save space with
-- ReplacingMergeTree(<version>) ORDER BY <key>. Merges run when ClickHouse
-- chooses, so the package still picks the latest version itself, reading
-- each table in the order of its sorting key below, as a stream; a table
-- with another sorting key gives the same rows, sorted whole in memory
-- (macros/bigcommerce.sql).
--
-- The database is a query parameter, the package's bigcommerce_input_database:
--   clickhouse client --param_db=bigcommerce_raw --multiquery < input.sql
CREATE DATABASE IF NOT EXISTS {db:Identifier};

-- https://developer.bigcommerce.com/docs/rest-management/orders#get-all-orders
-- Every order the API returns, archived ones (is_deleted) and incomplete ones
-- (status 0, an abandoned checkout) included: GET /v2/orders lists them with
-- is_deleted=true and status_id=0 filters. The package leaves both out.
CREATE TABLE IF NOT EXISTS {db:Identifier}.orders
(
    id UInt64,                                  -- id
    customer_id UInt64,                         -- customer_id; 0 for a guest
    date_created DateTime('UTC'),               -- date_created, when the order was placed
    -- date_modified, "the date of the last modification": any change of the
    -- order, a status, a refund, a shipment or a note, changes it.
    date_modified DateTime('UTC'),
    -- status_id: 0 Incomplete, 1 Pending, 2 Shipped, 3 Partially Shipped,
    -- 4 Refunded, 5 Cancelled, 6 Declined, 7 Awaiting Payment, 8 Awaiting
    -- Pickup, 9 Awaiting Shipment, 10 Completed, 11 Awaiting Fulfillment,
    -- 12 Manual Verification Required, 13 Disputed, 14 Partially Refunded.
    status_id UInt16,
    -- payment_status, the order's payment state, a read-only enum
    -- (https://docs.bigcommerce.com/openapi/management/orders.v2.yaml, schema
    -- order_RespOnly): additional action required, authorized, captured,
    -- capture pending, declined, held for review, paid, partially refunded,
    -- pending, refunded, void, void pending, or an empty string where no
    -- payment was recorded (an order made by hand or through the API). The
    -- package maps it to financial_status (models/orders.sql); a loader
    -- sends '' for a missing one, never NULL.
    payment_status String,
    is_deleted Bool,                            -- is_deleted: archived in the control panel
    -- is_tax_inclusive_pricing: whether prices were entered with tax. It
    -- decides which amounts the store keeps exact (the inc-tax ones with
    -- tax-inclusive prices, the ex-tax ones otherwise) and in which base the
    -- discounts are.
    is_tax_inclusive_pricing Bool,
    subtotal_ex_tax Decimal(18, 4),             -- subtotal_ex_tax: goods before discounts, without tax
    subtotal_inc_tax Decimal(18, 4),            -- subtotal_inc_tax: goods before discounts, with tax
    shipping_cost_ex_tax Decimal(18, 4),        -- shipping_cost_ex_tax
    total_inc_tax Decimal(18, 4),               -- total_inc_tax, what the customer pays
    -- total_tax: tax on goods and shipping, after discounts. Not
    -- inc_tax - ex_tax of the subtotal, which is before them.
    total_tax Decimal(18, 4),
    coupon_discount Decimal(18, 4),             -- coupon_discount
    discount_amount Decimal(18, 4),             -- discount_amount: automatic promotions and manual discounts
    -- The currency amounts are in (the one the customer paid in), the
    -- store's own, and the fixed rate between them. The last two are in the
    -- API of a store with Multi-Currency only: NULL elsewhere, and the
    -- package then takes rate 1 and default_currency_code.
    default_currency_code String,               -- default_currency_code
    store_default_currency_code Nullable(String), -- store_default_currency_code
    -- store_default_to_transactional_exchange_rate: the amounts of the order
    -- divided by it are in the store's currency (0.65 for AUD paid in USD).
    store_default_to_transactional_exchange_rate Nullable(Decimal(18, 10)),
    order_source String,                        -- order_source: www, external, manual, ...
    billing_email Nullable(String),             -- billing_address.email
    billing_country_iso2 Nullable(String),      -- billing_address.country_iso2
    billing_state Nullable(String),             -- billing_address.state, the name as typed
    billing_city Nullable(String),              -- billing_address.city
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (id, date_modified);

-- https://developer.bigcommerce.com/docs/rest-management/orders/order-products
-- One row per product line of the order's version it came with.
CREATE TABLE IF NOT EXISTS {db:Identifier}.order_lines
(
    id UInt64,                                  -- id
    order_id UInt64,
    order_date_modified DateTime('UTC'),        -- the date_modified of the order this line came with
    product_id UInt64,                          -- product_id; 0 for an item with no catalog product
    variant_id UInt64,                          -- variant_id; 0 for none
    sku Nullable(String),                       -- sku
    name String,                                -- name
    quantity UInt32,                            -- quantity, as ordered
    total_ex_tax Decimal(18, 4),                -- total_ex_tax: before the line's discounts
    total_inc_tax Decimal(18, 4),               -- total_inc_tax: before the line's discounts
    total_tax Decimal(18, 4),                   -- total_tax: after them (checked on a store, see README.md)
    -- Sum of applied_discounts[].amount: the line's share of promotions and
    -- coupons, in the base of the order's prices (with tax when they include
    -- it). discounted_total_inc_tax is the line after them, with tax.
    applied_discount_total Decimal(18, 4),
    quantity_refunded UInt32,                   -- quantity_refunded; refund_amount is 0 and not used
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (order_id, id, order_date_modified);

-- https://developer.bigcommerce.com/docs/rest-management/orders/order-shipping-addresses
-- The order's first shipping address (the lowest id): a loader may send more,
-- the package takes the first. An order without one (downloads, pickup) has
-- no row.
CREATE TABLE IF NOT EXISTS {db:Identifier}.order_shipping_addresses
(
    id UInt64,                                  -- id
    order_id UInt64,
    order_date_modified DateTime('UTC'),        -- the date_modified of the order this address came with
    country_iso2 Nullable(String),              -- country_iso2
    state Nullable(String),                     -- state, the name as typed
    city Nullable(String),                      -- city
    zip Nullable(String),                       -- zip
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (order_id, id, order_date_modified);

-- https://developer.bigcommerce.com/docs/rest-management/orders/order-coupons
CREATE TABLE IF NOT EXISTS {db:Identifier}.order_coupons
(
    id UInt64,                                  -- id
    order_id UInt64,
    order_date_modified DateTime('UTC'),        -- the date_modified of the order this coupon came with
    code String,                                -- code
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (order_id, id, order_date_modified);

-- https://developer.bigcommerce.com/docs/rest-management/order-refunds
-- GET /v3/orders/{order_id}/payment_actions/refunds, or the store-wide
-- GET /v3/orders/payment_actions/refunds. The only source of refunds: an
-- order's refunded_amount and its products' refund_amount are not used. A
-- refund never changes, so every version of it is the same; the loader adds
-- the refunds of an order it loads again.
CREATE TABLE IF NOT EXISTS {db:Identifier}.refunds
(
    id UInt64,                                  -- id
    order_id UInt64,                            -- order_id
    created DateTime('UTC'),                    -- created (UTC), the date the refund counts on
    -- total_amount: what was paid back, goods, shipping and tax, in the
    -- currency the order was paid in.
    total_amount Decimal(18, 4),
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (order_id, id, created);

-- items[] of a refund. A product item is item_type PRODUCT, its item_id the
-- order product's id (order_lines.id); the others (SHIPPING, HANDLING,
-- WRAPPING, ORDER, GIFT_CERTIFICATE) take back an amount, with no units.
CREATE TABLE IF NOT EXISTS {db:Identifier}.refund_items
(
    refund_id UInt64,
    order_id UInt64,
    item_type String,                           -- item_type
    item_id UInt64,                             -- item_id
    quantity UInt32,                            -- quantity; 0 where the API sends none
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (refund_id, item_type, item_id);

-- https://developer.bigcommerce.com/docs/rest-catalog/products
-- Every product of the catalog, sold or not. A load of the products modified
-- since the last one (V3 date_modified:min) adds each of them again. A
-- deleted product is gone from the API; the loader learns of it by
-- reloading every product and finding it missing, and adds a version with
-- deleted_at and date_modified both at the time it noticed. The package
-- drops a product whose latest version has deleted_at; it reads nothing else
-- of that version, so a loader that knows only the id sends the other
-- columns empty.
CREATE TABLE IF NOT EXISTS {db:Identifier}.products
(
    id UInt64,                                  -- id
    name String,                                -- name
    brand_id UInt64,                            -- brand_id; 0 for none
    categories Array(UInt64),                   -- categories: the ids of the categories the product is in
    is_visible Bool,                            -- is_visible: shown on the storefront
    availability String,                        -- availability: available, disabled or preorder
    date_modified DateTime('UTC'),              -- date_modified; the time of the deletion for a deleted product
    deleted_at Nullable(DateTime('UTC')),       -- when the loader found it deleted; NULL while the product exists
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (id, date_modified);

-- https://developer.bigcommerce.com/docs/rest-catalog/categories
-- GET /v3/catalog/categories: every category, nested by parent_id (the
-- export recipe in README.md reads this one). The catalog is small: a
-- loader reloads all of it each time, and the package takes the latest load
-- of each id. A deleted category is gone from the API; the loader adds a
-- version with deleted_at, as for products.
CREATE TABLE IF NOT EXISTS {db:Identifier}.categories
(
    id UInt64,                                  -- id
    parent_id UInt64,                           -- parent_id; 0 for a category at the top
    name String,                                -- name
    deleted_at Nullable(DateTime('UTC')),       -- when the loader found it deleted; NULL while it exists
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (id, loaded_at);

-- https://developer.bigcommerce.com/docs/rest-catalog/brands
-- Reloaded whole each time, as the categories.
CREATE TABLE IF NOT EXISTS {db:Identifier}.brands
(
    id UInt64,                                  -- id
    name String,                                -- name
    deleted_at Nullable(DateTime('UTC')),       -- when the loader found it deleted; NULL while it exists
    loaded_at DateTime64(6, 'UTC') DEFAULT now64(6) -- when the load inserted the row (header)
)
ENGINE = MergeTree
ORDER BY (id, loaded_at);
