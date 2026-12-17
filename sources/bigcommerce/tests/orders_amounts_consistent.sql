-- An order's amounts add up: nothing negative, and no more refunded than
-- paid. Its lines are compared with its subtotal in
-- order_lines_make_subtotal.
SELECT order_id, total, refunded_total
FROM {{ ref('orders') }}
WHERE total < 0 OR refunded_total < 0
   OR discount_total < 0 OR shipping_total < 0 OR tax_total < 0
   OR refunded_total > total
