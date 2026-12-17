{{ config(unique_key='order_id', order_by='(order_date, order_id, line_id)',
          pre_hook="{{ bigcommerce_delete_removed() }}") }}
-- One row per product line of an order: the lines of the order's latest
-- version (input.sql), each as last loaded. Lines of archived orders and of
-- abandoned checkouts are left out, with the orders (orders.sql).
-- Keyed by order_id for refreshing: an order's lines are replaced together,
-- so a line missing from its order's latest version goes too.
{% if is_incremental() %}
-- Orders of which any row was loaded since the last run: the lines of a
-- version may come in a later insert than the order, and a refund and the
-- order's status (the flag of its reports) change nothing in the line's
-- row but the flag, which the order carries.
{% set kept_ids = bigcommerce_changed_orders() %}
{% set kept = "id IN " ~ kept_ids %}
{% set kept_by_order = "order_id IN " ~ kept_ids %}
{% else %}
{% set kept = 'true' %}
{% set kept_by_order = 'true' %}
{% endif %}
WITH
-- The orders the lines belong to, with what the line's amounts need:
-- whether prices include tax, and the rate that converts them to the
-- store's currency (bigcommerce_rate).
orders AS (
    SELECT id, date_created, date_modified, status_id, is_tax_inclusive_pricing,
           {{ bigcommerce_rate() }} AS rate
    FROM {{ bigcommerce_latest('orders', 'id', where=kept, select='id, date_created, date_modified, status_id, is_deleted, is_tax_inclusive_pricing, store_default_to_transactional_exchange_rate, loaded_at') }}
    WHERE {{ bigcommerce_is_order() }}
)
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    l.id AS line_id,
    l.order_id AS order_id,
    -- The flag of the line's order (orders.in_sales_reports).
    {{ bigcommerce_in_sales_reports('o.status_id') }} AS in_sales_reports,
    nullIf(l.product_id, 0) AS product_id,
    nullIf(l.variant_id, 0) AS variant_id,
    l.sku AS sku,
    l.name AS title,
    toInt64(l.quantity) AS quantity,
    -- Units left after refunds: the line's quantity_refunded counts them,
    -- partial refunds too (its refund_amount stays 0 and is not used).
    toInt64(greatest(l.quantity, l.quantity_refunded) - l.quantity_refunded) AS current_quantity,
    -- After every discount and without tax. total_inc_tax and total_ex_tax
    -- are before the line's discounts (applied_discounts), total_tax after
    -- them (checked on a store, README.md). With prices that include tax the
    -- discounts have tax in them, and so does total_inc_tax: take the
    -- discounts and then the tax off. With prices that do not, both are
    -- without tax.
    {{ bigcommerce_money('if(o.is_tax_inclusive_pricing, l.total_inc_tax - l.applied_discount_total - l.total_tax, l.total_ex_tax - l.applied_discount_total)') }} AS line_total,
    -- Taken back by refunds: the units of quantity_refunded, and their
    -- share of the line after discounts and without tax. A refund names the
    -- units, not an amount per line: the amount of a refund is in refunds.
    toInt64(least(l.quantity_refunded, l.quantity)) AS returned_quantity,
    if(l.quantity = 0, toDecimal128(0, 8),
       toDecimal128(round(line_total * returned_quantity / l.quantity, 8), 8)) AS returned_amount,
    -- The order's latest date_modified: the version these lines came with.
    o.date_modified AS order_updated_at,
    toDate(o.date_created, '{{ var("bigcommerce_timezone") }}') AS order_date,
    -- Tax on the line after discounts, as the line states it.
    {{ bigcommerce_money('l.total_tax') }} AS line_tax,
    -- The line's discounts without tax: its price without tax less its
    -- amount after discounts when prices include tax (the discount has tax
    -- in it, which is taken off at the line's own rate), the discounts
    -- themselves otherwise. A line without discounts has none, whatever
    -- the rounding of its tax says.
    if(l.applied_discount_total = 0, toDecimal128(0, 8),
       {{ bigcommerce_money('if(o.is_tax_inclusive_pricing, l.total_ex_tax - (l.total_inc_tax - l.applied_discount_total - l.total_tax), l.applied_discount_total)') }}) AS discount_total,
    -- When the line was loaded; the next incremental run starts from it.
    l.loaded_at AS loaded_at
FROM {{ bigcommerce_latest('order_lines', 'order_id, id, order_date_modified', version='order_date_modified', where=kept_by_order) }} AS l
INNER JOIN orders AS o ON l.order_id = o.id AND l.order_date_modified = o.date_modified
{{ bigcommerce_query_settings() }}
