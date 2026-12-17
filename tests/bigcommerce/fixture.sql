-- Hand-written BigCommerce rows for the package's checks (tests/bigcommerce
-- /check_numbers.py): a store in AUD with Multi-Currency, time zone
-- Australia/Sydney (UTC+10 all through the fixture), loaded into the tables
-- of sources/bigcommerce/input.sql. The input database is the query
-- parameter db, as in input.sql. Every `loaded_at` is explicit: the loads
-- are a version log (input.sql), and some orders have several versions.
--
-- Orders, the state of each latest version (times UTC, Sydney = +10 h):
--   1001  customer 1, prices with tax, July 1 12:00 Sydney. Two products
--         (2 Graphic Tees at 110, a Mug at 55), a promotion of 27.50 and
--         the coupon SAVE5 of 5.50 (both with tax, shared by the lines
--         4:1), shipping 11 (10 and 1 tax). Total 253, tax 23, then
--         partially refunded (status 14): 1 Tee and the shipping, 107.80
--         (version 1: status 11, no refund)
--   1002  customer 1, prices with tax, July 20: the shape of the sandbox
--         store's order 140. 2 Mugs at 136.58, promotion 27.32, shipping
--         10 (9.09 and 0.91 tax). Total 255.84, tax 23.26. Refund 122.92
--         of 1 Mug (status 14), July 22
--   1003  customer 2, prices without tax, July 5: 4 Graphic Tees at 25,
--         promotion 10 and the coupons TEN (10) and WELCOME, shipping 10,
--         tax 9. Total 99. Its first version, loaded at 01:00, is customer
--         3's: the order was moved to customer 2 at 02:00. It is no order
--         of customer 3's: 1004 is their first, however the build runs
--         (an incremental run that changes 1004 alone, by its refund,
--         numbers the orders of customer 3 and must not read 1003's
--         first version)
--   1004  customer 3, paid in USD at 0.65 (AUD 1 = USD 0.65), prices with
--         tax, July 10: 1 Cap, shipping 6.50 plus tax, total USD 71.50 =
--         AUD 110. Refund of USD 32.50 = AUD 50 with no items (status 14)
--   1005  customer 4, prices without tax, July 6: 1 Mug, shipping 10, tax
--         6, total 66, refunded whole on July 7 (status 4)
--   1006  customer 5, prices without tax, July 8: 2 Graphic Tees, total 44,
--         paid (captured). Versions: status 11 (July 8), Cancelled (July 9
--         03:00), edited while cancelled on July 10 and July 11. A
--         cancelled paid order stays paid and has no sales events
--   1007  customer 5, prices without tax, July 15: 3 Caps and a custom
--         engraving with no product (10), total 44, Completed, a manual
--         order with no payment recorded (payment_status ''). The
--         customer's first counted order: 1006 is cancelled
--   1008  customer 6, July 18: five versions. The latest by date_modified
--         is July 20 01:00, loaded twice with that date_modified: the
--         later load wins, 5 Mugs, total 35. An older version loaded late
--         (2026-07-22) loses
--   1009  customer 7, archived (is_deleted) on July 24; its version
--         before was loaded. In no table
--   1011  customer 8, June 30 23:59:59 Sydney (13:59:59 UTC), a retired
--         product (deleted from the catalog), total 10
--   1012  customer 9, July 1 00:00:00 Sydney (14:00:00 UTC), total 20
--   1013  customer 10, July 25: a store without Multi-Currency: no store
--         currency and no rate. 1 Hidden item, tax 5, total 55
--   1014  a guest paying in USD at an uneven rate, 0.650005 (AUD 1 = USD
--         0.650005), prices without tax, August 10: 1 Cap, tax 6.50, total
--         USD 71.50 = AUD 109.99915385. Refunded in full in two parts,
--         USD 32.50 and USD 39.00 (status 4): converted one by one they
--         come to 109.99915386 (49.99961539 + 59.99953847), a hundred
--         millionth more than the order. Not in the reports
--   1100  status 0 Incomplete (an abandoned checkout), 512: in no table
--   11xx  guests, one per other status, 2^k each: 1101 Pending 1,
--         1102 Shipped 2, 1103 Partially Shipped 4, 1106 Declined 8,
--         1107 Awaiting Payment 16, 1108 Awaiting Pickup 32,
--         1109 Awaiting Shipment 64, 1112 Manual Verification Required
--         128, 1113 Disputed 256, 1114 Cancelled 1024 (no payment
--         recorded), 1115 Awaiting Payment 2048 (payment_status void)
-- payment_status, which financial_status follows but for a refund (status
-- 4 and 14): captured for the paid orders (1013 says paid), additional
-- action required for 1101, declined for 1106, authorized for 1107,
-- capture pending for 1109, held for review for 1112, void for 1115. Empty
-- (no payment recorded, as on a manual order) for 1007, 1102, 1103 and
-- 1114: it follows the status, paid for Completed 1007, Shipped 1102 and
-- Partially Shipped 1103, unpaid for Cancelled 1114. An early version of
-- 1008 has '' too (Awaiting Fulfillment: paid), the later ones captured.
-- Catalog: categories Clothing > T-Shirts > Graphic, Sale; 'Old' is
-- deleted; brand Acme, 'Gone' is deleted; products 101 Graphic Tee (Acme,
-- Graphic and Sale), 102 Mug (Acme, Sale; an earlier version was named
-- 'Mug (old)'), 103 Cap (preorder), 104 Retired (deleted), 105 Hidden
-- (not visible, in the deleted brand and category).

INSERT INTO {db:Identifier}.orders VALUES
-- (id, customer_id, date_created, date_modified, status_id, payment_status, is_deleted, is_tax_inclusive_pricing,
--  subtotal_ex_tax, subtotal_inc_tax, shipping_cost_ex_tax, total_inc_tax, total_tax, coupon_discount, discount_amount,
--  default_currency_code, store_default_currency_code, store_default_to_transactional_exchange_rate, order_source,
--  billing_email, billing_country_iso2, billing_state, billing_city, loaded_at)
(1001, 1, '2026-07-01 02:00:00', '2026-07-01 02:00:00', 11, 'captured', false, true,
 250, 275, 10, 253, 23, 5.5, 27.5, 'AUD', 'AUD', 1, 'www',
 'carol@example.com', 'AU', 'New South Wales', 'Sydney', '2026-07-01 03:00:00'),
(1001, 1, '2026-07-01 02:00:00', '2026-07-03 03:00:00', 14, 'captured', false, true,
 250, 275, 10, 253, 23, 5.5, 27.5, 'AUD', 'AUD', 1, 'www',
 'carol@example.com', 'AU', 'New South Wales', 'Sydney', '2026-07-03 04:00:00'),
(1002, 1, '2026-07-20 04:00:00', '2026-07-22 05:00:00', 14, 'captured', false, true,
 248.3273, 273.16, 9.09, 255.84, 23.26, 0, 27.32, 'AUD', 'AUD', 1, 'manual',
 'carol@example.com', 'AU', 'Victoria', 'Melbourne', '2026-07-22 06:00:00'),
-- 1003 was placed under customer 3's account and moved to customer 2 later.
(1003, 3, '2026-07-05 00:30:00', '2026-07-05 00:30:00', 11, 'captured', false, false,
 100, 110, 10, 99, 9, 10, 10, 'AUD', 'AUD', 1, 'www',
 'erin@example.com', 'AU', 'Queensland', 'Brisbane', '2026-07-05 01:00:00'),
(1003, 2, '2026-07-05 00:30:00', '2026-07-05 02:00:00', 11, 'captured', false, false,
 100, 110, 10, 99, 9, 10, 10, 'AUD', 'AUD', 1, 'www',
 'dan@example.com', 'AU', 'Queensland', 'Brisbane', '2026-07-05 03:00:00'),
(1004, 3, '2026-07-10 06:00:00', '2026-07-12 00:30:00', 14, 'captured', false, true,
 58.5, 64.35, 6.5, 71.5, 6.5, 0, 0, 'USD', 'AUD', 0.65, 'www',
 'erin@example.com', 'US', 'California', 'San Francisco', '2026-07-12 01:00:00'),
(1005, 4, '2026-07-06 03:00:00', '2026-07-07 02:30:00', 4, 'captured', false, false,
 50, 55, 10, 66, 6, 0, 0, 'AUD', 'AUD', 1, 'external',
 'frank@example.com', 'AU', 'Western Australia', 'Perth', '2026-07-07 03:00:00'),
(1006, 5, '2026-07-08 01:00:00', '2026-07-08 01:00:00', 11, 'captured', false, false,
 40, 44, 0, 44, 4, 0, 0, 'AUD', 'AUD', 1, 'www',
 'grace@example.com', 'AU', 'South Australia', 'Adelaide', '2026-07-08 02:00:00'),
(1006, 5, '2026-07-08 01:00:00', '2026-07-09 03:00:00', 5, 'captured', false, false,
 40, 44, 0, 44, 4, 0, 0, 'AUD', 'AUD', 1, 'www',
 'grace@example.com', 'AU', 'South Australia', 'Adelaide', '2026-07-09 04:00:00'),
(1006, 5, '2026-07-08 01:00:00', '2026-07-10 05:00:00', 5, 'captured', false, false,
 40, 44, 0, 44, 4, 0, 0, 'AUD', 'AUD', 1, 'www',
 'grace@example.com', 'AU', 'South Australia', 'Adelaide', '2026-07-10 06:00:00'),
(1006, 5, '2026-07-08 01:00:00', '2026-07-11 07:00:00', 5, 'captured', false, false,
 40, 44, 0, 44, 4, 0, 0, 'AUD', 'AUD', 1, 'www',
 'grace@example.com', 'AU', 'South Australia', 'Adelaide', '2026-07-11 08:00:00'),
(1007, 5, '2026-07-15 02:00:00', '2026-07-16 02:00:00', 10, '', false, false,
 40, 44, 0, 44, 4, 0, 0, 'AUD', 'AUD', 1, 'manual',
 'grace@example.com', 'AU', 'South Australia', 'Adelaide', '2026-07-16 03:00:00'),
-- 1008: the latest version by date_modified is July 20 01:00, loaded twice.
(1008, 6, '2026-07-18 02:00:00', '2026-07-18 02:00:00', 11, '', false, false,
 20, 20, 0, 20, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'heidi@example.com', 'AU', 'Tasmania', 'Hobart', '2026-07-18 03:00:00'),
(1008, 6, '2026-07-18 02:00:00', '2026-07-19 01:00:00', 11, '', false, false,
 25, 25, 0, 25, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'heidi@example.com', 'AU', 'Tasmania', 'Hobart', '2026-07-19 02:00:00'),
(1008, 6, '2026-07-18 02:00:00', '2026-07-20 01:00:00', 10, 'captured', false, false,
 30, 30, 0, 30, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'heidi@example.com', 'AU', 'Tasmania', 'Hobart', '2026-07-20 02:00:00'),
(1008, 6, '2026-07-18 02:00:00', '2026-07-20 01:00:00', 10, 'captured', false, false,
 35, 35, 0, 35, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'heidi@example.com', 'AU', 'Tasmania', 'Hobart', '2026-07-20 08:00:00'),
(1008, 6, '2026-07-18 02:00:00', '2026-07-19 01:00:00', 2, 'captured', false, false,
 99, 99, 0, 99, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'heidi@example.com', 'AU', 'Tasmania', 'Hobart', '2026-07-22 00:00:00'),
(1009, 7, '2026-07-23 01:00:00', '2026-07-23 01:00:00', 2, 'captured', false, false,
 500, 500, 0, 500, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'ivan@example.com', 'AU', 'Victoria', 'Geelong', '2026-07-23 02:00:00'),
(1009, 7, '2026-07-23 01:00:00', '2026-07-24 01:00:00', 2, 'captured', true, false,
 500, 500, 0, 500, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'ivan@example.com', 'AU', 'Victoria', 'Geelong', '2026-07-24 02:00:00'),
(1011, 8, '2026-06-30 13:59:59', '2026-06-30 13:59:59', 2, 'captured', false, false,
 10, 10, 0, 10, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'judy@example.com', 'AU', 'Victoria', 'Melbourne', '2026-06-30 15:00:00'),
(1012, 9, '2026-06-30 14:00:00', '2026-06-30 14:00:00', 2, 'captured', false, false,
 20, 20, 0, 20, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 'karl@example.com', 'AU', 'Victoria', 'Melbourne', '2026-06-30 15:00:00'),
(1013, 10, '2026-07-25 02:00:00', '2026-07-25 02:00:00', 10, 'paid', false, false,
 50, 55, 0, 55, 5, 0, 0, 'AUD', NULL, NULL, 'www',
 'liam@example.com', 'AU', 'Victoria', 'Melbourne', '2026-07-25 03:00:00'),
(1014, 0, '2026-08-10 03:00:00', '2026-08-10 05:30:00', 4, 'captured', false, false,
 65, 71.5, 0, 71.5, 6.5, 0, 0, 'USD', 'AUD', 0.650005, 'www',
 NULL, NULL, NULL, NULL, '2026-08-10 06:00:00'),
(1100, 0, '2026-08-01 02:00:00', '2026-08-01 02:00:00', 0, '', false, false,
 512, 512, 0, 512, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-01 03:00:00'),
(1101, 0, '2026-08-02 02:00:00', '2026-08-02 02:00:00', 1, 'additional action required', false, false,
 1, 1, 0, 1, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-02 03:00:00'),
(1102, 0, '2026-08-03 02:00:00', '2026-08-03 02:00:00', 2, '', false, false,
 2, 2, 0, 2, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-03 03:00:00'),
(1103, 0, '2026-08-04 02:00:00', '2026-08-04 02:00:00', 3, '', false, false,
 4, 4, 0, 4, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-04 03:00:00'),
(1106, 0, '2026-08-05 02:00:00', '2026-08-05 02:00:00', 6, 'declined', false, false,
 8, 8, 0, 8, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-05 03:00:00'),
(1107, 0, '2026-08-06 02:00:00', '2026-08-06 02:00:00', 7, 'authorized', false, false,
 16, 16, 0, 16, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-06 03:00:00'),
(1108, 0, '2026-08-07 02:00:00', '2026-08-07 02:00:00', 8, 'captured', false, false,
 32, 32, 0, 32, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-07 03:00:00'),
(1109, 0, '2026-08-08 02:00:00', '2026-08-08 02:00:00', 9, 'capture pending', false, false,
 64, 64, 0, 64, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-08 03:00:00'),
(1112, 0, '2026-08-09 02:00:00', '2026-08-09 02:00:00', 12, 'held for review', false, false,
 128, 128, 0, 128, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-09 03:00:00'),
(1113, 0, '2026-08-10 02:00:00', '2026-08-10 02:00:00', 13, 'captured', false, false,
 256, 256, 0, 256, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-10 03:00:00'),
(1114, 0, '2026-08-10 04:00:00', '2026-08-10 04:00:00', 5, '', false, false,
 1024, 1024, 0, 1024, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-10 05:00:00'),
(1115, 0, '2026-08-10 06:00:00', '2026-08-10 06:00:00', 7, 'void', false, false,
 2048, 2048, 0, 2048, 0, 0, 0, 'AUD', 'AUD', 1, 'www',
 NULL, NULL, NULL, NULL, '2026-08-10 07:00:00');

INSERT INTO {db:Identifier}.order_lines VALUES
-- (id, order_id, order_date_modified, product_id, variant_id, sku, name, quantity,
--  total_ex_tax, total_inc_tax, total_tax, applied_discount_total, quantity_refunded, loaded_at)
-- 1001: the discounts (33 with tax) shared 4:1 by price; the tax is after them.
(100101, 1001, '2026-07-01 02:00:00', 101, 1011, 'TEE-G', 'Graphic Tee', 2, 200, 220, 17.6, 26.4, 0, '2026-07-01 03:00:01'),
(100102, 1001, '2026-07-01 02:00:00', 102, 1021, 'MUG', 'Mug', 1, 50, 55, 4.4, 6.6, 0, '2026-07-01 03:00:01'),
(100101, 1001, '2026-07-03 03:00:00', 101, 1011, 'TEE-G', 'Graphic Tee', 2, 200, 220, 17.6, 26.4, 1, '2026-07-03 04:00:01'),
(100102, 1001, '2026-07-03 03:00:00', 102, 1021, 'MUG', 'Mug', 1, 50, 55, 4.4, 6.6, 0, '2026-07-03 04:00:01'),
(100201, 1002, '2026-07-22 05:00:00', 102, 1021, 'MUG', 'Mug', 2, 248.3273, 273.16, 22.35, 27.32, 1, '2026-07-22 06:00:01'),
(100301, 1003, '2026-07-05 00:30:00', 101, 1011, 'TEE-G', 'Graphic Tee', 4, 100, 110, 8, 20, 0, '2026-07-05 01:00:01'),
(100301, 1003, '2026-07-05 02:00:00', 101, 1011, 'TEE-G', 'Graphic Tee', 4, 100, 110, 8, 20, 0, '2026-07-05 03:00:01'),
(100401, 1004, '2026-07-12 00:30:00', 103, 1031, 'CAP', 'Cap', 1, 58.5, 64.35, 5.85, 0, 0, '2026-07-12 01:00:01'),
(100501, 1005, '2026-07-07 02:30:00', 102, 1021, 'MUG', 'Mug', 1, 50, 55, 5, 0, 1, '2026-07-07 03:00:01'),
(100601, 1006, '2026-07-08 01:00:00', 101, 1011, 'TEE-G', 'Graphic Tee', 2, 40, 44, 4, 0, 0, '2026-07-08 02:00:01'),
(100601, 1006, '2026-07-11 07:00:00', 101, 1011, 'TEE-G', 'Graphic Tee', 2, 40, 44, 4, 0, 0, '2026-07-11 08:00:01'),
(100701, 1007, '2026-07-16 02:00:00', 103, 1031, 'CAP', 'Cap', 3, 30, 33, 3, 0, 0, '2026-07-16 03:00:01'),
(100702, 1007, '2026-07-16 02:00:00', 0, 0, NULL, 'Engraving', 1, 10, 11, 1, 0, 0, '2026-07-16 03:00:01'),
(100801, 1008, '2026-07-18 02:00:00', 102, 1021, 'MUG', 'Mug', 2, 20, 20, 0, 0, 0, '2026-07-18 03:00:01'),
(100801, 1008, '2026-07-19 01:00:00', 102, 1021, 'MUG', 'Mug', 3, 25, 25, 0, 0, 0, '2026-07-19 02:00:01'),
(100801, 1008, '2026-07-20 01:00:00', 102, 1021, 'MUG', 'Mug', 4, 30, 30, 0, 0, 0, '2026-07-20 02:00:01'),
(100801, 1008, '2026-07-20 01:00:00', 102, 1021, 'MUG', 'Mug', 5, 35, 35, 0, 0, 0, '2026-07-20 08:00:01'),
(100801, 1008, '2026-07-19 01:00:00', 102, 1021, 'MUG', 'Mug', 9, 99, 99, 0, 0, 0, '2026-07-22 00:00:01'),
(100901, 1009, '2026-07-23 01:00:00', 103, 1031, 'CAP', 'Cap', 1, 500, 500, 0, 0, 0, '2026-07-23 02:00:01'),
(100901, 1009, '2026-07-24 01:00:00', 103, 1031, 'CAP', 'Cap', 1, 500, 500, 0, 0, 0, '2026-07-24 02:00:01'),
(101101, 1011, '2026-06-30 13:59:59', 104, 1041, 'RETIRED', 'Retired', 1, 10, 10, 0, 0, 0, '2026-06-30 15:00:01'),
(101201, 1012, '2026-06-30 14:00:00', 103, 1031, 'CAP', 'Cap', 2, 20, 20, 0, 0, 0, '2026-06-30 15:00:01'),
(101301, 1013, '2026-07-25 02:00:00', 105, 1051, 'HIDDEN', 'Hidden', 1, 50, 55, 5, 0, 0, '2026-07-25 03:00:01'),
(101401, 1014, '2026-08-10 05:30:00', 103, 1031, 'CAP', 'Cap', 1, 65, 71.5, 6.5, 0, 1, '2026-08-10 06:00:01'),
(110001, 1100, '2026-08-01 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 512, 512, 0, 0, 0, '2026-08-01 03:00:01'),
(110101, 1101, '2026-08-02 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 1, 1, 0, 0, 0, '2026-08-02 03:00:01'),
(110201, 1102, '2026-08-03 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 2, 2, 0, 0, 0, '2026-08-03 03:00:01'),
(110301, 1103, '2026-08-04 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 4, 4, 0, 0, 0, '2026-08-04 03:00:01'),
(110601, 1106, '2026-08-05 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 8, 8, 0, 0, 0, '2026-08-05 03:00:01'),
(110701, 1107, '2026-08-06 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 16, 16, 0, 0, 0, '2026-08-06 03:00:01'),
(110801, 1108, '2026-08-07 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 32, 32, 0, 0, 0, '2026-08-07 03:00:01'),
(110901, 1109, '2026-08-08 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 64, 64, 0, 0, 0, '2026-08-08 03:00:01'),
(111201, 1112, '2026-08-09 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 128, 128, 0, 0, 0, '2026-08-09 03:00:01'),
(111301, 1113, '2026-08-10 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 256, 256, 0, 0, 0, '2026-08-10 03:00:01');

INSERT INTO {db:Identifier}.order_shipping_addresses VALUES
-- (id, order_id, order_date_modified, country_iso2, state, city, zip, loaded_at)
(1, 1001, '2026-07-01 02:00:00', 'AU', 'New South Wales', 'Sydney', '2000', '2026-07-01 03:00:01'),
(1, 1001, '2026-07-03 03:00:00', 'AU', 'New South Wales', 'Sydney', '2000', '2026-07-03 04:00:01'),
(1, 1002, '2026-07-22 05:00:00', 'AU', 'Victoria', 'Melbourne', '3000', '2026-07-22 06:00:01'),
(1, 1003, '2026-07-05 00:30:00', 'AU', 'Queensland', 'Brisbane', '4000', '2026-07-05 01:00:01'),
(1, 1003, '2026-07-05 02:00:00', 'AU', 'Queensland', 'Brisbane', '4000', '2026-07-05 03:00:01'),
(1, 1004, '2026-07-12 00:30:00', 'US', 'California', 'San Francisco', '94105', '2026-07-12 01:00:01'),
(1, 1005, '2026-07-07 02:30:00', 'AU', 'Western Australia', 'Perth', '6000', '2026-07-07 03:00:01'),
(1, 1006, '2026-07-11 07:00:00', 'AU', 'South Australia', 'Adelaide', '5000', '2026-07-11 08:00:01'),
(1, 1007, '2026-07-16 02:00:00', 'AU', 'South Australia', 'Adelaide', '5000', '2026-07-16 03:00:01'),
(1, 1008, '2026-07-20 01:00:00', 'AU', 'Tasmania', 'Hobart', '7000', '2026-07-20 08:00:01'),
-- 1012 has two addresses (split shipment): the lowest id is its address.
(2, 1012, '2026-06-30 14:00:00', 'NZ', NULL, 'Auckland', '1010', '2026-06-30 15:00:01'),
(1, 1012, '2026-06-30 14:00:00', 'AU', 'Victoria', 'Melbourne', '3000', '2026-06-30 15:00:01'),
-- 1011 and 1013 are digital: no address.
(1, 1102, '2026-08-03 02:00:00', 'AU', 'Victoria', 'Melbourne', '3000', '2026-08-03 03:00:01');

INSERT INTO {db:Identifier}.order_coupons VALUES
-- (id, order_id, order_date_modified, code, loaded_at)
(1, 1001, '2026-07-01 02:00:00', 'SAVE5', '2026-07-01 03:00:01'),
(1, 1001, '2026-07-03 03:00:00', 'SAVE5', '2026-07-03 04:00:01'),
(1, 1003, '2026-07-05 00:30:00', 'TEN', '2026-07-05 01:00:01'),
(1, 1003, '2026-07-05 02:00:00', 'TEN', '2026-07-05 03:00:01'),
(2, 1003, '2026-07-05 02:00:00', 'WELCOME', '2026-07-05 03:00:01'),
-- The same coupon listed twice counts once.
(3, 1003, '2026-07-05 02:00:00', 'TEN', '2026-07-05 03:00:01');

INSERT INTO {db:Identifier}.refunds VALUES
-- (id, order_id, created, total_amount, loaded_at)
(5001, 1001, '2026-07-03 01:00:00', 107.8, '2026-07-03 04:00:02'),
(5002, 1002, '2026-07-22 05:00:00', 122.92, '2026-07-22 06:00:02'),
-- USD 32.50 of an order paid in USD: AUD 50 at 0.65, no items.
(5003, 1004, '2026-07-12 00:00:00', 32.5, '2026-07-12 01:00:02'),
(5004, 1005, '2026-07-07 02:00:00', 66, '2026-07-07 03:00:02'),
-- The same refund loaded twice counts once.
(5004, 1005, '2026-07-07 02:00:00', 66, '2026-07-07 04:00:02'),
-- 1014's USD 71.50 in two parts: together they are the order's total.
(5006, 1014, '2026-08-10 04:00:00', 32.5, '2026-08-10 06:00:02'),
(5007, 1014, '2026-08-10 05:00:00', 39, '2026-08-10 06:00:02');

INSERT INTO {db:Identifier}.refund_items VALUES
-- (refund_id, order_id, item_type, item_id, quantity, loaded_at)
(5001, 1001, 'PRODUCT', 100101, 1, '2026-07-03 04:00:02'),
(5001, 1001, 'SHIPPING', 1001, 0, '2026-07-03 04:00:02'),
(5002, 1002, 'PRODUCT', 100201, 1, '2026-07-22 06:00:02'),
(5004, 1005, 'PRODUCT', 100501, 1, '2026-07-07 03:00:02'),
(5004, 1005, 'SHIPPING', 1005, 0, '2026-07-07 03:00:02'),
(5004, 1005, 'PRODUCT', 100501, 1, '2026-07-07 04:00:02'),
(5004, 1005, 'SHIPPING', 1005, 0, '2026-07-07 04:00:02'),
(5006, 1014, 'PRODUCT', 101401, 1, '2026-08-10 06:00:02');

INSERT INTO {db:Identifier}.categories VALUES
-- (id, parent_id, name, deleted_at, loaded_at)
(10, 0, 'Clothing', NULL, '2026-06-01 00:00:00'),
(11, 10, 'T-Shirts', NULL, '2026-06-01 00:00:00'),
(12, 11, 'Graphic', NULL, '2026-06-01 00:00:00'),
(13, 0, 'Sale', NULL, '2026-06-01 00:00:00'),
(14, 0, 'Old', '2026-06-15 00:00:00', '2026-06-15 01:00:00');

INSERT INTO {db:Identifier}.brands VALUES
-- (id, name, deleted_at, loaded_at)
(1, 'Acme', NULL, '2026-06-01 00:00:00'),
(2, 'Gone', '2026-06-15 00:00:00', '2026-06-15 01:00:00');

INSERT INTO {db:Identifier}.products VALUES
-- (id, name, brand_id, categories, is_visible, availability, date_modified, deleted_at, loaded_at)
(101, 'Graphic Tee', 1, [12, 13], true, 'available', '2026-06-01 00:00:00', NULL, '2026-06-01 00:00:00'),
(102, 'Mug (old)', 1, [13], true, 'available', '2026-06-01 00:00:00', NULL, '2026-06-01 00:00:00'),
(102, 'Mug', 1, [13], true, 'available', '2026-06-20 00:00:00', NULL, '2026-06-20 01:00:00'),
(103, 'Cap', 0, [], true, 'preorder', '2026-06-01 00:00:00', NULL, '2026-06-01 00:00:00'),
(104, 'Retired', 0, [10], true, 'available', '2026-06-01 00:00:00', NULL, '2026-06-01 00:00:00'),
(104, 'Retired', 0, [10], true, 'available', '2026-06-25 00:00:00', '2026-06-25 00:00:00', '2026-06-25 01:00:00'),
(105, 'Hidden', 2, [14], false, 'available', '2026-06-01 00:00:00', NULL, '2026-06-01 00:00:00');
