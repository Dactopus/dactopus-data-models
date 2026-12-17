{{ config(severity=env_var('DACTOPUS_STRICT_TESTS', 'warn')) }}
-- A line carries the flag of its order (orders.in_sales_reports): none
-- differs. A warning: a run can land between the insert of an order's new
-- status and its lines' flag, and the next run completes them. CI makes it
-- an error (DACTOPUS_STRICT_TESTS=error).
SELECT l.line_id, l.order_id, l.in_sales_reports, o.in_sales_reports AS order_in_sales_reports
FROM {{ ref('order_lines') }} AS l
INNER JOIN {{ ref('orders') }} AS o ON o.order_id = l.order_id
WHERE l.in_sales_reports != o.in_sales_reports
