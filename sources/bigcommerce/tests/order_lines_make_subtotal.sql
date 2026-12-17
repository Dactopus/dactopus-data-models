{{ config(severity=env_var('DACTOPUS_STRICT_TESTS', 'warn')) }}
-- An order's lines after discounts and without tax make its subtotal (total
-- less shipping and tax). Amounts are converted from the currency the
-- customer paid in and stored to eight decimals, and BigCommerce rounds a
-- tax per line, so a cent of difference is allowed. An order with a handling
-- or wrapping fee has it in the subtotal and not in its lines (the
-- package does not read it, README.md): it shows here.
-- Lines are compared only when those of the order's latest version are
-- in: a run can land between the insert of a version and of its lines,
-- and the next run completes the order. A warning for the same reason: CI
-- makes it an error (DACTOPUS_STRICT_TESTS=error).
SELECT o.order_id, o.subtotal, l.line_total
FROM {{ ref('orders') }} AS o
INNER JOIN
(
    SELECT order_id, order_updated_at, sum(line_total) AS line_total
    FROM {{ ref('order_lines') }}
    GROUP BY order_id, order_updated_at
) AS l ON l.order_id = o.order_id AND l.order_updated_at = o.updated_at
WHERE abs(o.subtotal - l.line_total) > 0.01
