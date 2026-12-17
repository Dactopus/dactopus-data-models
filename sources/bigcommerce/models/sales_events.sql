{{ config(materialized='table', order_by='(event_date, event_id)') }}
-- One row per sales event, the store's sales over time: an order at the
-- time it was placed and each of its refunds at the time it was made.
-- Orders the store's Orders report leaves out have no events, and neither
-- do their refunds. A cancelled order is one of them: the report counts by
-- an order's current status, so it is in none of its days, the day it was
-- placed included, and nothing here takes it back later (as WooCommerce's
-- reports, not Shopify's).
-- Rebuilt from orders and refunds on every run: two narrow reads, and the
-- events cannot drift from the orders they come from.
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    concat('order-', toString(order_id)) AS event_id,
    'order' AS event_type,
    order_id,
    order_date AS event_date,
    order_time AS event_time,
    total AS amount
FROM {{ ref('orders') }}
WHERE in_sales_reports
UNION ALL
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    concat('refund-', toString(refund_id)) AS event_id,
    'refund' AS event_type,
    order_id,
    refund_date AS event_date,
    refund_time AS event_time,
    -refunded_amount AS amount
FROM {{ ref('refunds') }}
WHERE order_id IN (SELECT order_id FROM {{ ref('orders') }} WHERE in_sales_reports)
{{ bigcommerce_query_settings() }}
