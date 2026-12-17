{{ config(materialized='table', order_by='product_id') }}
-- One row per product of the catalog, sold or not: the latest version of
-- each product (input.sql). A deleted product is gone. Rebuilt whole at
-- every run: the catalog is small next to the orders, and the date of a
-- product's last sale changes with every order.
WITH
latest AS (
    SELECT id, name, is_visible, availability, deleted_at
    FROM {{ bigcommerce_latest('products', 'id', select='id, name, is_visible, availability, deleted_at, date_modified, loaded_at') }}
),
-- The latest day each product sold on, in the store's time zone: lines of
-- orders the store's reports count. A line carries its order's date and
-- its flag, so no order is joined.
sold AS (
    SELECT product_id, toNullable(max(order_date)) AS last_sold_date
    FROM {{ ref('order_lines') }}
    WHERE product_id IS NOT NULL AND in_sales_reports
    GROUP BY product_id
)
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    p.id AS product_id,
    -- The product's name as it is now; a line keeps the name it sold under.
    p.name AS title,
    -- A product is active when a customer can buy it: shown on the storefront
    -- and not disabled (availability disabled: not purchasable). Anything
    -- else is a draft: BigCommerce has no archived product. NULL for an
    -- availability BigCommerce adds later.
    multiIf(p.availability NOT IN ('available', 'disabled', 'preorder'), NULL,
            p.is_visible AND p.availability != 'disabled', 'active', 'draft') AS status,
    s.last_sold_date AS last_sold_date
FROM latest AS p
LEFT JOIN sold AS s ON s.product_id = p.id
WHERE p.deleted_at IS NULL
{{ bigcommerce_query_settings() }}
