{{ config(materialized='table', order_by='(product_id, brand)') }}
-- One row per product and its brand, as it is now: a BigCommerce product
-- has at most one. A product without a brand has no row; a deleted product
-- and a deleted brand neither.
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    p.id AS product_id,
    b.name AS brand
FROM {{ bigcommerce_latest('products', 'id', select='id, brand_id, deleted_at, date_modified, loaded_at') }} AS p
INNER JOIN {{ bigcommerce_latest('brands', 'id', version=None, select='id, name, deleted_at, loaded_at') }} AS b ON b.id = p.brand_id
WHERE p.deleted_at IS NULL AND b.deleted_at IS NULL
{{ bigcommerce_query_settings() }}
