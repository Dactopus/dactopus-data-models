-- Hand-written BigCommerce rows for the retention windows
-- (customers.second_order_within_N_days), loaded with fixture.sql into a
-- database of their own: check_numbers.py --windows asks about them there.
-- The windows need first orders from a year before the fixture's last
-- load. The input database is the query parameter db, as in input.sql.
--
-- Each order is a Cap at 60, Shipped, in a store with Multi-Currency (AUD,
-- rate 1), loaded the day after it was placed, but 2110, whose last
-- version comes at 15:00 UTC on August 10: 01:00 on August 11 in Sydney. The
-- last load of orders is then August 11 in the store's zone and August 10
-- in UTC, so a clock read in UTC would leave 2104's year open. Customers,
-- first and second orders (12:00 in Sydney):
--   11  2101 July 1, 2025; 2102 June 1, 2026: 335 days
--   12  2103 August 9, 2025, alone: its year ended August 9, 2026
--   13  2104 August 10, 2025, alone: its year ended August 10, 2026
--   14  2105 August 11, 2025, alone: its year ends August 11, 2026
--   15  2106 May 1, 2026; 2108 July 30: 90 days, the day the 90-day window
--       ends. The cancelled order 2107, May 11, is neither.
--   16  2109 June 1, 2026; 2110 July 15: 44 days

INSERT INTO {db:Identifier}.orders VALUES
-- (id, customer_id, date_created, date_modified, status_id, payment_status, is_deleted, is_tax_inclusive_pricing,
--  subtotal_ex_tax, subtotal_inc_tax, shipping_cost_ex_tax, total_inc_tax, total_tax, coupon_discount, discount_amount,
--  default_currency_code, store_default_currency_code, store_default_to_transactional_exchange_rate, order_source,
--  billing_email, billing_country_iso2, billing_state, billing_city, loaded_at)
(2101, 11, '2025-07-01 02:00:00', '2025-07-02 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm11@example.com', 'AU', 'Victoria', 'Melbourne', '2025-07-02 03:00:00'),
(2102, 11, '2026-06-01 02:00:00', '2026-06-02 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm11@example.com', 'AU', 'Victoria', 'Melbourne', '2026-06-02 03:00:00'),
(2103, 12, '2025-08-09 02:00:00', '2025-08-10 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm12@example.com', 'AU', 'Victoria', 'Melbourne', '2025-08-10 03:00:00'),
(2104, 13, '2025-08-10 02:00:00', '2025-08-11 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm13@example.com', 'AU', 'Victoria', 'Melbourne', '2025-08-11 03:00:00'),
(2105, 14, '2025-08-11 02:00:00', '2025-08-12 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm14@example.com', 'AU', 'Victoria', 'Melbourne', '2025-08-12 03:00:00'),
(2106, 15, '2026-05-01 02:00:00', '2026-05-02 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm15@example.com', 'AU', 'Victoria', 'Melbourne', '2026-05-02 03:00:00'),
(2107, 15, '2026-05-11 02:00:00', '2026-05-12 02:00:00', 5, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm15@example.com', 'AU', 'Victoria', 'Melbourne', '2026-05-12 03:00:00'),
(2108, 15, '2026-07-30 02:00:00', '2026-07-31 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm15@example.com', 'AU', 'Victoria', 'Melbourne', '2026-07-31 03:00:00'),
(2109, 16, '2026-06-01 02:00:00', '2026-06-02 02:00:00', 2, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm16@example.com', 'AU', 'Victoria', 'Melbourne', '2026-06-02 03:00:00'),
(2110, 16, '2026-07-15 02:00:00', '2026-08-10 15:00:00', 11, 'captured', false, false,
 60, 60, 0, 60, 0, 0, 0, 'AUD', 'AUD', 1, 'www', 'm16@example.com', 'AU', 'Victoria', 'Melbourne', '2026-08-10 15:00:00');

INSERT INTO {db:Identifier}.order_lines VALUES
-- (id, order_id, order_date_modified, product_id, variant_id, sku, name, quantity,
--  total_ex_tax, total_inc_tax, total_tax, applied_discount_total, quantity_refunded, loaded_at)
(210101, 2101, '2025-07-02 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2025-07-02 03:00:01'),
(210201, 2102, '2026-06-02 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2026-06-02 03:00:01'),
(210301, 2103, '2025-08-10 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2025-08-10 03:00:01'),
(210401, 2104, '2025-08-11 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2025-08-11 03:00:01'),
(210501, 2105, '2025-08-12 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2025-08-12 03:00:01'),
(210601, 2106, '2026-05-02 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2026-05-02 03:00:01'),
(210701, 2107, '2026-05-12 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2026-05-12 03:00:01'),
(210801, 2108, '2026-07-31 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2026-07-31 03:00:01'),
(210901, 2109, '2026-06-02 02:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2026-06-02 03:00:01'),
(211001, 2110, '2026-08-10 15:00:00', 103, 1031, 'CAP', 'Cap', 1, 60, 60, 0, 0, 0, '2026-08-10 15:00:01');
