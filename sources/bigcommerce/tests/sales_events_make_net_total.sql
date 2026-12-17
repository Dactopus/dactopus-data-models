{{ config(severity=env_var('DACTOPUS_STRICT_TESTS', 'warn')) }}
-- The sales events of an order the reports count add up to its net_total:
-- the order less its refunds. sales_events.net_revenue by the month of the
-- order then equals the orders' net_total. A warning: a run between the loads of an order
-- and its refunds can see them differ, and the next run completes them.
-- CI makes it an error (DACTOPUS_STRICT_TESTS=error).
SELECT o.order_id, o.net_total, e.amount
FROM {{ ref('orders') }} AS o
LEFT JOIN
(
    SELECT order_id, sum(amount) AS amount
    FROM {{ ref('sales_events') }}
    GROUP BY order_id
) AS e ON e.order_id = o.order_id
WHERE o.in_sales_reports AND o.net_total != ifNull(e.amount, 0)
