{{ config(unique_key='refund_id', order_by='(refund_date, refund_id)',
          pre_hook="{{ bigcommerce_delete_removed() }}") }}
-- One row per refund, as the V3 refunds API returns it (input.sql): the
-- only source of refunds, dated by `created`. The amount is what was paid
-- back, goods, shipping and tax, converted to the store's currency by its
-- order's rate. Refunds of archived orders are left out, with the orders
-- (orders.sql).
-- A refund's order is read from the input, not from the orders model: the
-- orders model sums the refunds, so reading it here would make a cycle.
{% if is_incremental() %}
-- Refunds of the orders of which any row was loaded since the last run: a
-- change of the order's status moves its refunds in or out of the store's
-- reports, and a refund's items may come in a later insert than the refund.
{% set kept_ids = bigcommerce_changed_orders() %}
{% set kept_by_order = "order_id IN " ~ kept_ids %}
{% set kept = "id IN " ~ kept_ids %}
{% else %}
{% set kept_by_order = 'true' %}
{% set kept = 'true' %}
{% endif %}
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    r.id AS refund_id,
    r.order_id AS order_id,
    -- The flag of the refund's order (orders.in_sales_reports), from the
    -- order's own status.
    {{ bigcommerce_in_sales_reports('o.status_id') }} AS in_sales_reports,
    -- `created` in the store's time zone, the date the refund counts on.
    toDate(r.created, '{{ var("bigcommerce_timezone") }}') AS refund_date,
    r.created AS refund_time,
    -- The conversion of what the order's refunds had paid back by this one
    -- (their sum up to it, in the order of their time) less that of the sum
    -- before it, so the refunds of an order add up to the conversion of
    -- their sum. Each converted and rounded on its own, the two parts of an
    -- order refunded in full could come to a hundred millionth more than
    -- its total (orders.sql), and its net_total would go below 0.
    {{ bigcommerce_money('r.paid_back') }} - {{ bigcommerce_money('r.paid_back - r.total_amount') }} AS refunded_amount,
    -- Units refunded: the product items of the refund. A refund of
    -- shipping or an amount alone takes none back.
    toUInt64(ifNull(q.quantity, 0)) AS refunded_quantity,
    -- When the refund was loaded; the next incremental run starts from it.
    r.loaded_at AS loaded_at
FROM
(
    SELECT *, sum(total_amount) OVER (PARTITION BY order_id ORDER BY created, id
                                      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS paid_back
    FROM {{ bigcommerce_latest('refunds', 'order_id, id', version='created', where=kept_by_order) }}
) AS r
INNER JOIN
(
    SELECT id, status_id, {{ bigcommerce_rate() }} AS rate
    FROM {{ bigcommerce_latest('orders', 'id', where=kept, select='id, status_id, is_deleted, store_default_to_transactional_exchange_rate, date_modified, loaded_at') }}
    WHERE {{ bigcommerce_is_order() }}
) AS o ON o.id = r.order_id
LEFT JOIN
(
    SELECT refund_id, sum(quantity) AS quantity
    FROM {{ bigcommerce_latest('refund_items', 'refund_id, item_type, item_id', version=None, where="item_type = 'PRODUCT' AND " ~ kept_by_order) }}
    GROUP BY refund_id
) AS q ON q.refund_id = r.id
{{ bigcommerce_query_settings() }}
