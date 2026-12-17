{{ config(unique_key='order_id', order_by='(order_date, order_id)',
          pre_hook="{{ bigcommerce_delete_removed() }}") }}
-- One row per order: the latest version of each order (input.sql), archived
-- orders (is_deleted) and abandoned checkouts (status 0) left out.
{% if is_incremental() %}
-- Orders of which any row was loaded since the last run (orders, their
-- products, address or coupons, refunds or refund items), and every order
-- of the customers of those the order table itself delivered again, under
-- any version: a change of status or date renumbers the customer's other
-- orders. An order moved to another customer, or one archived since, renumbers
-- the previous customer too: that one comes from this table as well, as an
-- input that collapses old versions (input.sql) may have lost it.
-- Only these orders are read with all their columns. The customer's
-- sequence is numbered from a few columns over these orders and every
-- order of their customers: an order kept for its refund alone brings
-- its customer's other orders into the numbering, not into the rebuild.
{% set changed = bigcommerce_changed_orders() %}
{% set orders_loaded = bigcommerce_loaded_since('orders', 'id') %}
{% set kept_ids = "(SELECT id FROM " ~ source('bigcommerce_raw', 'orders') ~ "
    WHERE id IN " ~ changed ~ "
       OR customer_id != 0 AND customer_id IN (SELECT customer_id FROM " ~ source('bigcommerce_raw', 'orders') ~ "
                          WHERE id IN " ~ orders_loaded ~ ")
       OR customer_id != 0 AND customer_id IN (SELECT toUInt64(customer_id) FROM " ~ this ~ "
                          WHERE order_id IN " ~ orders_loaded ~ " AND customer_id IS NOT NULL))" %}
{% set kept = "id IN " ~ kept_ids %}
{% set kept_by_order = "order_id IN " ~ kept_ids %}
{% set numbered = "id IN " ~ kept_ids ~ " OR customer_id != 0 AND customer_id IN (SELECT customer_id FROM "
    ~ source('bigcommerce_raw', 'orders') ~ " WHERE id IN " ~ kept_ids ~ ")" %}
{% else %}
{% set kept = 'true' %}
{% set kept_by_order = 'true' %}
{% set numbered = 'true' %}
{% endif %}
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    o.id AS order_id,
    -- The number the customer sees in the email and on the confirmation page.
    toString(o.id) AS order_number,
    -- date_created in bigcommerce_timezone. The reports use the zone the
    -- store had when the order was placed, which the package does not
    -- follow (README.md).
    toDate(o.date_created, '{{ var("bigcommerce_timezone") }}') AS order_date,
    o.date_created AS order_time,
    -- The order's payment_status, lower-cased. Its documented values
    -- (docs.bigcommerce.com/openapi/management/orders.v2.yaml, schema
    -- order_RespOnly, field payment_status, a read-only enum): additional
    -- action required, authorized, captured, capture pending, declined,
    -- held for review, paid, partially refunded, pending, refunded, void,
    -- void pending, and the empty string. Captured and paid are paid.
    -- Authorized and capture pending are money not yet taken, as Shopify's
    -- AUTHORIZED, and additional action required, declined, held for review
    -- and pending are unpaid. Void and void pending are voided. Refunded
    -- (status 4) and Partially Refunded (status 14) come first: the order's
    -- refunds are the record of them. Empty means no payment was recorded,
    -- which is what an order made by hand or through the API gets
    -- (payment_method Manual), shipped or not: the status then says
    -- whether the order is past payment (Shipped, Partially Shipped,
    -- Awaiting Pickup, Awaiting Shipment, Completed, Awaiting Fulfillment,
    -- Disputed: paid) or not (Pending, Cancelled, Declined, Awaiting
    -- Payment, Manual Verification Required: unpaid). A cancelled order
    -- keeps its payment state; is_cancelled tells it apart. A value
    -- BigCommerce adds later is NULL and fails the not_null test.
    multiIf(
        o.status_id = 14, 'partially_refunded',
        o.status_id = 4, 'refunded',
        lower(o.payment_status) IN ('captured', 'paid'), 'paid',
        lower(o.payment_status) IN ('authorized', 'capture pending', 'additional action required', 'declined',
                                    'held for review', 'pending'), 'unpaid',
        lower(o.payment_status) IN ('void', 'void pending'), 'voided',
        lower(o.payment_status) = 'refunded', 'refunded',
        lower(o.payment_status) = 'partially refunded', 'partially_refunded',
        o.payment_status = '' AND o.status_id IN (2, 3, 8, 9, 10, 11, 13), 'paid',
        o.payment_status = '' AND o.status_id IN (1, 5, 6, 7, 12), 'unpaid',
        NULL) AS financial_status,
    -- Shipped and Completed are fulfilled, Partially Shipped partly. Awaiting
    -- Pickup and Awaiting Shipment are packed and not sent. A refunded order
    -- keeps no record of whether it was sent before: it is unfulfilled here.
    multiIf(
        o.status_id IN (2, 10), 'fulfilled',
        o.status_id = 3, 'partially_fulfilled',
        o.status_id IN (1, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14), 'unfulfilled',
        NULL) AS fulfillment_status,
    toBool(o.status_id = 5) AS is_cancelled,
    -- Whether the store's Orders report counts the order, by its current
    -- status (macros/bigcommerce.sql).
    {{ bigcommerce_in_sales_reports('o.status_id') }} AS in_sales_reports,
    CAST(o.order_source AS Nullable(String)) AS channel,
    -- Amounts are in the store's currency, converted from the one the
    -- customer paid in where the store has Multi-Currency (bigcommerce_rate).
    o.currency AS currency,
    -- The store's platform, for agents over stores of several (entities/commerce.yaml).
    CAST('bigcommerce' AS LowCardinality(String)) AS platform,
    a.country_iso2 AS shipping_country,
    a.state AS shipping_region,
    a.city AS shipping_city,
    o.billing_country_iso2 AS billing_country,
    o.billing_state AS billing_region,
    o.billing_city AS billing_city,
    accurateCast(nullIf(o.customer_id, 0), 'Nullable(Int64)') AS customer_id,
    n.customer_order_number AS customer_order_number,
    multiIf(customer_order_number = 1, 'new', customer_order_number > 1, 'repeat', NULL) AS new_vs_repeat,
    n.days_since_previous_order AS days_since_previous_order,
    n.months_since_first_order AS months_since_first_order,
    toInt64(l.item_quantity) AS item_quantity,
    length(cp.codes) AS discount_code_count,
    -- What the customer paid, with tax and shipping (total_inc_tax, in both
    -- tax modes).
    {{ bigcommerce_money('o.total_inc_tax') }} AS total,
    -- Goods after discounts, without tax. By the canon, the total less its
    -- shipping and tax, whichever way prices were entered.
    total - shipping_total - tax_total AS subtotal,
    -- coupon_discount and discount_amount, without tax: they are in the
    -- base of the store's prices, so with prices that include tax they have
    -- tax in them, taken off at the order's rate (the share of its goods'
    -- tax-free price in their price with tax: the lines' own rates, summed,
    -- would give the same unless several rates apply to one order).
    {{ bigcommerce_money('if(o.is_tax_inclusive_pricing AND o.subtotal_inc_tax > 0, toDecimal128(toDecimal128(o.coupon_discount + o.discount_amount, 10) * o.subtotal_ex_tax / o.subtotal_inc_tax, 10), toDecimal128(o.coupon_discount + o.discount_amount, 10))') }} AS discount_total,
    {{ bigcommerce_money('o.shipping_cost_ex_tax') }} AS shipping_total,
    -- total_tax, never the difference of the inc- and ex-tax amounts, which
    -- are before the discounts (README.md).
    {{ bigcommerce_money('o.total_tax') }} AS tax_total,
    rf.refunded_total AS refunded_total,
    -- What the order earned after refunds. A cancelled order earned
    -- nothing: BigCommerce cancels without refunding, even a paid order, and
    -- its sales reports leave it out.
    if(o.status_id = 5, toDecimal128(0, 8), total - refunded_total) AS net_total,
    o.date_modified AS updated_at,
    o.billing_email AS customer_email,
    o.status_id AS status_id,
    o.is_tax_inclusive_pricing AS taxes_included,
    cp.codes AS discount_codes,
    a.zip AS shipping_postcode,
    l.line_item_count AS line_item_count,
    -- When the version was loaded; the next incremental run starts from it.
    o.loaded_at AS loaded_at
FROM
(
    SELECT *, {{ bigcommerce_rate() }} AS rate, {{ bigcommerce_currency() }} AS currency
    FROM {{ bigcommerce_latest('orders', 'id', where=kept) }}
    WHERE {{ bigcommerce_is_order() }}
) AS o
LEFT JOIN
(
    -- The customer's orders the report counts, numbered by date_created
    -- over every such order of the customer in its latest version, as
    -- BigCommerce's report of new and returning customers numbers them: an
    -- order that is cancelled, unpaid, refunded in full or archived is no
    -- order of theirs and shifts nothing; a guest has no number. Days and
    -- months are between the dates of the numbered orders in the store's
    -- time zone: days since the customer's previous order, and calendar
    -- months since their first, -1 on the first itself (as Shopify's
    -- months_since_first_purchase). A few columns of every order a full
    -- build numbers; an incremental run reads them of every order too, as a
    -- stream by id (macros/bigcommerce.sql), and numbers those of the
    -- customers it renumbers. The filter comes after the latest version is
    -- picked, so an order moved to another customer is its latest customer's
    -- and not its old one's, and it keeps a customer's orders whole.
    SELECT
        id,
        CAST(row_number() OVER w AS Nullable(UInt64)) AS customer_order_number,
        toDate(date_created, '{{ var("bigcommerce_timezone") }}') AS day,
        if(customer_order_number > 1, dateDiff('day', lagInFrame(toNullable(day)) OVER w, day), NULL)
            AS days_since_previous_order,
        if(customer_order_number > 1, dateDiff('month', first_value(day) OVER w, day),
           if(customer_order_number = 1, -1, NULL)) AS months_since_first_order
    FROM {{ bigcommerce_latest('orders', 'id', select='id, customer_id, date_created, date_modified, status_id, is_deleted') }}
    WHERE {{ bigcommerce_is_order() }} AND {{ bigcommerce_in_sales_reports('status_id') }} AND customer_id != 0
      AND ({{ numbered }})
    WINDOW w AS (PARTITION BY customer_id ORDER BY date_created, id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
) AS n ON n.id = o.id
LEFT JOIN
(
    -- The first shipping address of the version of the order (the lowest id).
    SELECT order_id, order_date_modified,
           argMin(country_iso2, id) AS country_iso2, argMin(state, id) AS state,
           argMin(city, id) AS city, argMin(zip, id) AS zip
    FROM {{ bigcommerce_latest('order_shipping_addresses', 'order_id, id, order_date_modified', version='order_date_modified', where=kept_by_order) }}
    GROUP BY order_id, order_date_modified
) AS a ON a.order_id = o.id AND a.order_date_modified = o.date_modified
LEFT JOIN
(
    -- The codes of the coupons used, once each, in a fixed order.
    SELECT order_id, order_date_modified, arraySort(groupUniqArray(code)) AS codes
    FROM {{ bigcommerce_latest('order_coupons', 'order_id, id, order_date_modified', version='order_date_modified', where=kept_by_order) }}
    GROUP BY order_id, order_date_modified
) AS cp ON cp.order_id = o.id AND cp.order_date_modified = o.date_modified
LEFT JOIN
(
    SELECT order_id, count() AS line_item_count, sum(quantity) AS item_quantity
    FROM {{ ref('order_lines') }}
    -- Of the kept orders only: every order's lines would make a table of
    -- all orders again.
    WHERE {{ kept_by_order }}
    GROUP BY order_id
) AS l ON l.order_id = o.id
LEFT JOIN
(
    SELECT order_id, sum(refunded_amount) AS refunded_total
    FROM {{ ref('refunds') }}
    WHERE {{ kept_by_order }}
    GROUP BY order_id
) AS rf ON rf.order_id = o.id
{{ bigcommerce_query_settings() }}
