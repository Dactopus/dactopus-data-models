{{ config(materialized='table', order_by='(product_id, category_path)') }}
-- One row per product and each of its categories (the ids of its
-- categories) as they are now, and every category above them: categories
-- nest by parent_id, and a product in T-Shirts, under Clothing, is in
-- Clothing too, as the store's category filter takes it. is_direct marks
-- the categories the product is in itself. A product in a category and in
-- one under it has one row for the parent, direct. A deleted category and
-- a deleted product have none; the lines of a deleted product keep no
-- category, as in Shopify's.
WITH
links AS MATERIALIZED (
    SELECT id AS product_id, arrayJoin(categories) AS category_id
    FROM {{ bigcommerce_latest('products', 'id', select='id, categories, deleted_at, date_modified, loaded_at') }}
    WHERE deleted_at IS NULL
),
-- Every category, for the parents of the products' ones.
tree AS MATERIALIZED (
    SELECT id AS category_id, parent_id, name
    FROM {{ bigcommerce_latest('categories', 'id', version=None, select='id, parent_id, name, deleted_at, loaded_at') }}
    WHERE deleted_at IS NULL
),
-- Each category and every category above it, itself at depth 0. The tree
-- has no cycles; the depth bounds it anyway.
ancestors AS MATERIALIZED (
    WITH RECURSIVE up AS (
        SELECT category_id, category_id AS ancestor_id, parent_id AS next_id, 0 AS depth FROM tree
        UNION ALL
        SELECT up.category_id, t.category_id, t.parent_id, up.depth + 1
        FROM up INNER JOIN tree AS t ON t.category_id = up.next_id
        WHERE up.next_id != 0 AND up.depth < 100
    )
    SELECT category_id, ancestor_id, depth FROM up
),
-- A category's names from the top down: Clothing > T-Shirts. Two
-- categories may share a name under different parents; their paths differ.
paths AS MATERIALIZED (
    SELECT a.category_id AS category_id,
           arrayStringConcat(arrayMap(x -> x.2, arrayReverseSort(x -> x.1, groupArray((a.depth, t.name)))), ' > ') AS path
    FROM ancestors AS a
    INNER JOIN tree AS t ON t.category_id = a.ancestor_id
    GROUP BY a.category_id
)
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    l.product_id AS product_id,
    any(t.name) AS category,
    any(p.path) AS category_path,
    toBool(max(a.depth = 0) = 1) AS is_direct
FROM links AS l
INNER JOIN ancestors AS a ON a.category_id = l.category_id
INNER JOIN tree AS t ON t.category_id = a.ancestor_id
INNER JOIN paths AS p ON p.category_id = a.ancestor_id
GROUP BY l.product_id, a.ancestor_id
{{ bigcommerce_query_settings() }}
