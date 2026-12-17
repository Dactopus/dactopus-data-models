{{ config(materialized='table', order_by='customer_id') }}
-- One row per customer with an order BigCommerce's Customers report counts:
-- the orders numbered in orders.customer_order_number, the ones the Orders
-- report counts too, by a customer with an account. A guest has no row,
-- and neither has an account whose orders are all cancelled, unpaid,
-- declined, refunded in full or archived. Dates are those of the numbered
-- orders, by date_created in the store's time zone. net_total is what the
-- customer's orders earned after refunds; the report's Total spent does not
-- take partial refunds off (README.md).
-- Rebuilt from orders on every run: one narrow read, and a customer cannot
-- drift from their orders, or keep a row when an order moves away.
SELECT
    {{ bigcommerce_source_id() }} AS source_id,
    -- Numbered orders have a customer.
    assumeNotNull(customer_id) AS customer_id,
    toDate(min(order_time), '{{ var("bigcommerce_timezone") }}') AS first_order_date,
    toDate(max(order_time), '{{ var("bigcommerce_timezone") }}') AS last_order_date,
    count() AS number_of_orders,
    sum(net_total) AS net_total,
    -- Retention windows: whether the customer's second order came within N
    -- days of the first (orders.days_since_previous_order of the second),
    -- NULL until the window is over: its last day, the first order's date
    -- + N, ended before the day of the last load of orders, the latest
    -- loaded_at of the orders built. A clock by today would move the windows
    -- with no new data, and an incremental run over unchanged input would
    -- change the table.
{%- for n in [30, 60, 90, 365] %}
    CAST(if(first_order_date + {{ n }} < last_load_date,
            ifNull(minIf(days_since_previous_order, customer_order_number = 2) <= {{ n }}, false),
            NULL) AS Nullable(Bool)) AS second_order_within_{{ n }}_days{{ ',' if not loop.last }}
{%- endfor %}
FROM {{ ref('orders') }}
CROSS JOIN (SELECT toDate(max(loaded_at), '{{ var("bigcommerce_timezone") }}') AS last_load_date FROM {{ ref('orders') }}) AS clock
WHERE customer_order_number IS NOT NULL
GROUP BY customer_id, last_load_date
{{ bigcommerce_query_settings() }}
