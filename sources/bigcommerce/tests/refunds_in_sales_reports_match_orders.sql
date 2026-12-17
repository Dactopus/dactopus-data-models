{{ config(severity=env_var('DACTOPUS_STRICT_TESTS', 'warn')) }}
-- A refund carries the flag of its order (orders.in_sales_reports): none
-- differs. The refunds model reads the order's status itself, not the
-- orders model, which sums the refunds. A warning, as for the lines; CI
-- makes it an error (DACTOPUS_STRICT_TESTS=error).
SELECT l.refund_id, l.order_id, l.in_sales_reports, o.in_sales_reports AS order_in_sales_reports
FROM {{ ref('refunds') }} AS l
INNER JOIN {{ ref('orders') }} AS o ON o.order_id = l.order_id
WHERE l.in_sales_reports != o.in_sales_reports
