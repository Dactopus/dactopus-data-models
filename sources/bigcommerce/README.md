# BigCommerce package

Maps a BigCommerce store's orders and catalog from the
[REST Management API](https://developer.bigcommerce.com/docs/rest-management)
(orders V2, order refunds V3, catalog V3) onto the `commerce` entities:
`orders`, `order_lines`, `refunds`, `sales_events`, `customers`,
`products`, `line_categories`, `line_brands`, `order_discount_codes`,
`product_categories` and `product_brands`. What the model answers and how
it defines sales, categories and customers:
[docs/commerce.md](../../docs/commerce.md). Installing the package in a
dbt project, time zones and several stores:
[docs/deployment.md](../../docs/deployment.md).

## Quick start

Try the package on the rows its tests use,
[`tests/bigcommerce/fixture.sql`](../../tests/bigcommerce/fixture.sql):
twenty-four orders of a store in Sydney and its five products, each a case
the package must get right (prices with and without tax, a coupon and a
promotion, a second currency and its refund, a refund of units and of
shipping, a cancelled order edited after it, an order archived, a guest, a
status of each kind, orders on both sides of midnight, several versions of
one order, a store without Multi-Currency, nested categories and a deleted
product). You need ClickHouse, dbt and dactopus-ossie-clickhouse, as in
the README's [Quick start](../../README.md#quick-start).

1. **Load** the input tables [`sources/bigcommerce/input.sql`](input.sql)
   and the rows. They have no label; their database and the label are dbt
   variables ([Variables](#variables)).

   ```bash
   clickhouse client --param_db=bigcommerce_sample_raw --multiquery < sources/bigcommerce/input.sql
   clickhouse client --param_db=bigcommerce_sample_raw --multiquery < tests/bigcommerce/fixture.sql
   ```

2. **Build** into a database of its own, in the store's time zone
   ([Variables](#variables)).

   ```bash
   CLICKHOUSE_DATABASE=bigcommerce_sample dbt build --project-dir sources/bigcommerce \
       --vars '{bigcommerce_input_database: bigcommerce_sample_raw, bigcommerce_timezone: Australia/Sydney}'
   ```

3. **Validate and check.** Validate the model, then compare
   `check_numbers.py`'s answers to 38 questions, in the zone of step 2,
   with numbers worked out by hand.

   ```bash
   dactopus-ossie-clickhouse validate entities/commerce.yaml --url http://user:password@host:8123/bigcommerce_sample --time-zone Australia/Sydney
   OSSIE_CLICKHOUSE_URL=http://user:password@host:8123/bigcommerce_sample OSSIE_CLICKHOUSE_TIME_ZONE=Australia/Sydney uv run tests/bigcommerce/check_numbers.py
   ```

4. **Ask.** Serve `entities/commerce.yaml` in the zone of step 2, so
   "today" is the store's date. Try net revenue, refunds by month, revenue
   by order status and by channel, repeat orders by shipping country, and
   revenue and returns by category and brand.

   ```bash
   dactopus-ossie-clickhouse serve entities/commerce.yaml \
       --url http://user:password@host:8123/bigcommerce_sample --time-zone Australia/Sydney
   ```

## Your store

1. **An API account.** In the control panel, Settings > API > Store-level
   API accounts, create an account with the read-only scopes Orders,
   Products and Information & settings (the last for the store's time
   zone). Keep the store hash (the part of the API path after `stores/`)
   and the access token. The export below sends GET requests only.
2. **The store's time zone and currency.** `GET /v2/store` returns the
   store's currency and its `timezone`: `name`, `dst_correction` and
   `raw_offset`, the offset from UTC in seconds in standard time
   ([Store Information V2](https://docs.bigcommerce.com/openapi/management/store-information.v2.yaml)).
   The reports date an order by that zone, and with `dst_correction` off
   they keep `raw_offset` all year. Set `bigcommerce_timezone`
   ([Variables](#variables)) to `name` where `dst_correction` is true,
   otherwise to the fixed zone of the offset: `UTC` for 0, `Etc/GMT-N` for
   UTC+N and `Etc/GMT+N` for UTC-N (the sign of the `Etc` zones is
   inverted). The export in step 3 works it out and writes it to
   `store.json`. On a sandbox store of `Europe/London` with the correction
   off, an order of 23:30 UTC on July 15 is on July 15 in the Orders report
   and one of 00:30 UTC on July 16 on July 16: `Europe/London` would put
   the first on July 16. An offset that is not whole hours (+5:30) with
   the correction off has no `Etc` zone: use `name` if that zone has no
   summer time.
3. **Export** the orders changed since a time and the catalog: save the
   script below as `export_bigcommerce.py` and run it with the store hash
   and the token, the first time from a date before the store's first
   order. The later loads take the time from the file `since` (step 6):

   ```bash
   BIGCOMMERCE_STORE_HASH=<hash> BIGCOMMERCE_ACCESS_TOKEN=<token> uv run --with certifi export_bigcommerce.py 2000-01-01T00:00:00Z data/bigcommerce
   ```

   The script:

   - reads the orders the control panel lists, then the archived ones,
     changed since the given time (`min_date_modified`), 250 at a time in
     the order of their ids, each request starting after the last id read
     (`min_id`): an order changed during a long export cannot shift a page
     and be skipped. For each order it reads its products, shipping
     addresses and coupons, page by page, and its refunds with their
     items (a request each, so a store with thousands of orders needs
     minutes). An order deleted for good between the list and these
     requests (a 404) is skipped, with all its rows;
   - reads the store's time zone and writes the zone for
     `bigcommerce_timezone` to `store.json` (step 2);
   - reads the catalog's products changed since, and every category and
     brand;
   - writes one JSON file per input table, with only the columns
     `input.sql` declares;
   - compares the ids of the catalog with `catalog_ids.json`, the list of
     the last loaded run: a product, category or brand of that list that
     is not in this run's list is requested by its id. Only a 404 marks it
     deleted, and it comes as a row with its deletion time; any other
     answer keeps it, since a listing skips a product when another is
     deleted while its pages are read;
   - writes last, after all the files, `next_catalog_ids.json` (the ids
     for the next comparison) and `next_since`, the time the export
     started less an hour (the hour covers a clock that differs from
     BigCommerce's). Step 4 makes them the list and `since` once the
     load has succeeded, so a failed load followed by a new export
     reads again what the failed one exported.

   It needs [uv](https://docs.astral.sh/uv/) to install `certifi`:
   python.org's Python on macOS does not see the system's root
   certificates.

   <details><summary>export_bigcommerce.py</summary>

   ```python
   import json, os, pathlib, ssl, sys, time, urllib.error, urllib.request
   from datetime import datetime, timedelta, timezone
   from decimal import Decimal
   from email.utils import parsedate_to_datetime
   import certifi

   store, token = os.environ["BIGCOMMERCE_STORE_HASH"], os.environ["BIGCOMMERCE_ACCESS_TOKEN"]
   since, out = sys.argv[1], pathlib.Path(sys.argv[2])
   BASE = f"https://api.bigcommerce.com/stores/{store}/"
   TLS = ssl.create_default_context(cafile=certifi.where())
   STARTED = datetime.now(timezone.utc)
   NOW = STARTED.strftime("%Y-%m-%d %H:%M:%S")


   class Gone(Exception):
       """A 404 on a resource that may have been deleted."""


   def get(path, gone_ok=False):
       """One GET request; None for a 204, no content. Waits and retries on a 429, 502 and 503.
       A 404 raises Gone when gone_ok, otherwise the export stops."""
       request = urllib.request.Request(BASE + path, headers={"X-Auth-Token": token, "Accept": "application/json"})
       for attempt in range(6):
           try:
               with urllib.request.urlopen(request, context=TLS) as response:
                   body = response.read()
                   return json.loads(body) if body else None
           except urllib.error.HTTPError as error:
               if error.code in (429, 502, 503):
                   time.sleep(2 ** attempt)
                   continue
               if error.code == 404 and gone_ok:
                   raise Gone(path)
               raise SystemExit(f"GET {path}: {error.code} {error.read().decode()[:300]}")
       raise SystemExit(f"GET {path}: gave up")


   def v2_pages(path):
       """Every row of a V2 list of an order, 250 at a time. Gone if the order is deleted."""
       page, sep = 1, "&" if "?" in path else "?"
       while True:
           rows = get(f"{path}{sep}limit=250&page={page}", gone_ok=True) or []
           yield from rows
           if len(rows) < 250:
               return
           page += 1


   def v3_pages(path):
       """Every row of a V3 list, 250 at a time."""
       page, sep = 1, "&" if "?" in path else "?"
       while True:
           body = get(f"{path}{sep}limit=250&page={page}")
           yield from body["data"]
           if page >= body["meta"]["pagination"]["total_pages"]:
               return
           page += 1


   def v2_orders(archived):
       """Every order changed since, by id, 250 at a time. The next request starts at the
       last id plus 1 (min_id), not at the next page: a list sorted by date moves when an
       order is changed during the export, and a page would skip one for good."""
       first = 0
       while True:
           rows = get(f"v2/orders?min_date_modified={since}&is_deleted={archived}&sort=id:asc&min_id={first}&limit=250") or []
           yield from rows
           if len(rows) < 250:
               return
           first = rows[-1]["id"] + 1


   def zone(timezone_of_store):
       """The zone for bigcommerce_timezone. With the DST correction off the store's reports
       keep raw_offset (seconds, standard time) all year, as a fixed Etc zone does."""
       if timezone_of_store["dst_correction"]:
           return timezone_of_store["name"]
       hours, rest = divmod(timezone_of_store["raw_offset"], 3600)
       if rest:
           return timezone_of_store["name"]  # not whole hours: no Etc zone
       return "UTC" if hours == 0 else f"Etc/GMT{-hours:+d}"


   def utc(text):
       """A time of the API, RFC 2822 (V2) or ISO 8601 (V3), as UTC text."""
       when = parsedate_to_datetime(text) if "," in text else datetime.fromisoformat(text)
       return when.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")


   def money(value):
       return str(Decimal(str(value))) if value not in (None, "") else "0"


   tables = {t: [] for t in ["orders", "order_lines", "order_shipping_addresses", "order_coupons",
                             "refunds", "refund_items", "products", "categories", "brands"]}

   for archived in ("false", "true"):
       for o in v2_orders(archived):
           oid, modified = o["id"], utc(o["date_modified"])
           part = {name: [] for name in tables}  # the order's rows, kept only if it is still there
           try:
               billing = o["billing_address"]
               rate = o.get("store_default_to_transactional_exchange_rate")
               part["orders"].append({
                   "id": oid, "customer_id": o["customer_id"], "date_created": utc(o["date_created"]),
                   "date_modified": modified, "status_id": o["status_id"], "payment_status": o.get("payment_status") or "", "is_deleted": o["is_deleted"],
                   "is_tax_inclusive_pricing": o["is_tax_inclusive_pricing"],
                   "subtotal_ex_tax": money(o["subtotal_ex_tax"]), "subtotal_inc_tax": money(o["subtotal_inc_tax"]),
                   "shipping_cost_ex_tax": money(o["shipping_cost_ex_tax"]), "total_inc_tax": money(o["total_inc_tax"]),
                   "total_tax": money(o["total_tax"]), "coupon_discount": money(o["coupon_discount"]),
                   "discount_amount": money(o["discount_amount"]),
                   "default_currency_code": o["default_currency_code"],
                   "store_default_currency_code": o.get("store_default_currency_code") or None,
                   "store_default_to_transactional_exchange_rate": money(rate) if rate else None,
                   "order_source": o["order_source"], "billing_email": billing.get("email"),
                   "billing_country_iso2": billing.get("country_iso2"), "billing_state": billing.get("state"),
                   "billing_city": billing.get("city")})
               for p in v2_pages(f"v2/orders/{oid}/products"):
                   part["order_lines"].append({
                       "id": p["id"], "order_id": oid, "order_date_modified": modified,
                       "product_id": p["product_id"], "variant_id": p["variant_id"], "sku": p["sku"] or None,
                       "name": p["name"], "quantity": p["quantity"], "total_ex_tax": money(p["total_ex_tax"]),
                       "total_inc_tax": money(p["total_inc_tax"]), "total_tax": money(p["total_tax"]),
                       "applied_discount_total": str(sum((Decimal(str(d["amount"])) for d in p["applied_discounts"]), Decimal(0))),
                       "quantity_refunded": p["quantity_refunded"]})
               for a in v2_pages(f"v2/orders/{oid}/shipping_addresses"):
                   part["order_shipping_addresses"].append({
                       "id": a["id"], "order_id": oid, "order_date_modified": modified,
                       "country_iso2": a["country_iso2"], "state": a["state"], "city": a["city"], "zip": a["zip"]})
               for c in v2_pages(f"v2/orders/{oid}/coupons"):
                   part["order_coupons"].append({"id": c["id"], "order_id": oid, "order_date_modified": modified,
                                                "code": c["code"]})
               for r in (get(f"v3/orders/{oid}/payment_actions/refunds", gone_ok=True) or {"data": []})["data"]:
                   part["refunds"].append({"id": r["id"], "order_id": oid, "created": utc(r["created"]),
                                           "total_amount": money(r["total_amount"])})
                   for i in r["items"]:
                       part["refund_items"].append({"refund_id": r["id"], "order_id": oid, "item_type": i["item_type"],
                                                    "item_id": i["item_id"], "quantity": i["quantity"] or 0})
           except Gone:  # deleted between the list and its sub-resources: skip it
               continue
           for name, rows in part.items():
               tables[name] += rows

   # The catalog: products changed since, every category and brand. An id of the
   # last loaded run's list that is not in this run's list is asked for by itself:
   # a 404 means it was deleted and it comes as a row with deleted_at set; any other
   # answer keeps it in the list. Pages shift when something is deleted during the
   # run, so a missing id alone proves nothing. A 404 on a product, category and
   # brand was checked on a store; the API reference does not state it.
   state_file = out / "catalog_ids.json"
   known = json.loads(state_file.read_text()) if state_file.exists() else {}
   ids = {"products": [], "categories": [], "brands": []}
   fields = "name,brand_id,categories,is_visible,availability,date_modified"
   for p in v3_pages(f"v3/catalog/products?include_fields={fields}&date_modified:min={since}"):
       tables["products"].append({"id": p["id"], "name": p["name"], "brand_id": p["brand_id"],
                                  "categories": p["categories"], "is_visible": p["is_visible"],
                                  "availability": p["availability"], "date_modified": utc(p["date_modified"])})
   ids["products"] = [p["id"] for p in v3_pages("v3/catalog/products?include_fields=id")]
   for c in v3_pages("v3/catalog/categories"):
       ids["categories"].append(c["id"])
       tables["categories"].append({"id": c["id"], "parent_id": c["parent_id"], "name": c["name"]})
   for b in v3_pages("v3/catalog/brands"):
       ids["brands"].append(b["id"])
       tables["brands"].append({"id": b["id"], "name": b["name"]})
   for table, kept in ids.items():
       for missing in sorted(set(known.get(table, [])) - set(kept)):
           try:
               get(f"v3/catalog/{table}/{missing}", gone_ok=True)
           except Gone:
               row = {"id": missing, "name": "", "deleted_at": NOW}
               if table == "products":
                   row.update(brand_id=0, categories=[], is_visible=False, availability="disabled", date_modified=NOW)
               if table == "categories":
                   row.update(parent_id=0)
               tables[table].append(row)
           else:
               kept.append(missing)  # still there: the listing skipped it

   out.mkdir(parents=True, exist_ok=True)
   store_zone = get("v2/store")["timezone"]
   (out / "store.json").write_text(json.dumps({"timezone": zone(store_zone), "name": store_zone["name"],
                                               "raw_offset": store_zone["raw_offset"],
                                               "dst_correction": store_zone["dst_correction"]}))
   print("timezone", zone(store_zone))
   for name, rows in tables.items():
       (out / f"{name}.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
       print(name, len(rows))
   # Written last, after every file above, and copied to catalog_ids.json and since only
   # once the load has succeeded (step 4). The hour covers a clock that differs from the API's.
   (out / "next_catalog_ids.json").write_text(json.dumps(ids))
   (out / "next_since").write_text((STARTED - timedelta(hours=1)).strftime("%Y-%m-%dT%H:%M:%SZ"))
   ```

   </details>

4. **Load** the files into the input tables. The loop skips an empty
   file (nothing of its kind changed, often refunds), since ClickHouse
   refuses an empty insert. It stops at the first insert that fails, and
   only after all succeeded it keeps `next_since` as `since` and
   `next_catalog_ids.json` as `catalog_ids.json`, which the next export
   reads:

   ```bash
   clickhouse client --param_db=bigcommerce_raw --multiquery < sources/bigcommerce/input.sql
   (
       set -e
       for t in orders order_lines order_shipping_addresses order_coupons refunds refund_items products categories brands; do
           if [ -s data/bigcommerce/$t.jsonl ]; then
               clickhouse client --query "INSERT INTO bigcommerce_raw.$t FORMAT JSONEachRow" < data/bigcommerce/$t.jsonl
           fi
       done
       cp data/bigcommerce/next_since data/bigcommerce/since
       cp data/bigcommerce/next_catalog_ids.json data/bigcommerce/catalog_ids.json
   )
   ```

5. **Build** with `bigcommerce_timezone` set to the store's zone, then
   validate and ask as above with it as `--time-zone`, at the database
   the tables went to (`CLICKHOUSE_DATABASE`, default `dactopus`).
6. **Next loads.** Export from the time in `since`, an hour before the
   start of the last loaded export, load as in step 4, and build again:
   the build is incremental. The start of the export, not the latest
   change loaded, is the point to resume from: the export reads orders
   by id, so an order changed during a long run, after its id was
   passed, is not read again, and the next run has to cover that time.
   The Management API gives no history of an order: any change, a status,
   a refund or a shipment, moves its `date_modified`, and the export
   delivers the whole order again as a new version, which the package
   reads the latest of. A version delivered twice is harmless.

   ```bash
   BIGCOMMERCE_STORE_HASH=<hash> BIGCOMMERCE_ACCESS_TOKEN=<token> uv run --with certifi export_bigcommerce.py "$(cat data/bigcommerce/since)" data/bigcommerce
   ```

## Variables

| Variable | Default | What it sets | Guarded |
| --- | --- | --- | --- |
| `bigcommerce_input_database` | `bigcommerce_raw` | the database of the input tables | no |
| `bigcommerce_source_id` | `bigcommerce` | the store's label in every row (`source_id`, [labels](../../docs/deployment.md#labels)) | yes |
| `bigcommerce_timezone` | `UTC` | the zone the store's reports date by, for order and refund dates: `timezone.name` of `GET /v2/store` where `dst_correction` is true, else the fixed zone of `raw_offset` ([Your store](#your-store)); the reports use the zone it had when the order was placed | yes |
| `bigcommerce_lookback_days` | `3` | the days an incremental run rereads before the latest data it has seen | no |

## Changing a setting

`orders`, `order_lines` and `refunds` are incremental: a run rebuilds only
what the input changed. A change of a guarded variable needs
`dbt build --full-refresh` once
([docs/deployment.md](../../docs/deployment.md#changing-a-setting)). The
dbt user needs `ALTER MODIFY COMMENT` (part of `ALTER TABLE`) and
`ALTER DELETE` on these three tables: an order archived in the store is
deleted from them.

## How the package reads the store

- **Versions.** The loader appends the whole order, with its products,
  address, coupons and refunds, each time it changes. The package takes
  the version with the latest `date_modified`, and of two loads of one
  version the later.
- **Amounts.** `orders.total` is `total_inc_tax`, the amount paid, in both
  tax modes of the store (`is_tax_inclusive_pricing`); `tax_total` is
  `total_tax`, never the difference of the amounts with and without tax,
  which are before discounts; `shipping_total` is `shipping_cost_ex_tax`;
  `subtotal` is the total less shipping and tax, the goods after discounts
  and without tax; `discount_total` is `coupon_discount` plus
  `discount_amount`, without tax: where prices include tax, those have tax
  in them, and the package takes it off at the order's rate.
- **Lines.** A line's revenue is its amount less its share of the order's
  discounts and, where prices include tax, its tax: `total_inc_tax` less
  `applied_discounts` less `total_tax`, which is after discounts.
  Returned units come from the line's `quantity_refunded`, and the
  returned amount is that share of the line.
- **Refunds.** Only the V3 order refunds, dated by their `created` time,
  in UTC. A refund's amount is `total_amount`; the lines never give an
  amount. A refund is converted to the store's currency as the sum of the
  order's refunds up to it less the sum before it, each converted and
  rounded to eight decimals, so the refunds of an order refunded in full
  add up to its total and not a hundred millionth over.
- **Currency.** Amounts of an order paid in a second currency are
  divided by `store_default_to_transactional_exchange_rate`, so every
  amount is in the store's currency, `store_default_currency_code`. A
  store without Multi-Currency has neither field: rate 1 and the order's
  `default_currency_code`.
- **Statuses.** `orders.in_sales_reports` is true for Shipped, Partially
  Shipped, Awaiting Pickup, Awaiting Shipment, Completed, Awaiting
  Fulfillment and Partially Refunded, the statuses the Orders report
  counts. An archived order and Incomplete (status 0, an abandoned
  checkout) are in no table. `is_cancelled` is Cancelled.
- **Payment and shipping state.** `financial_status` follows the order's
  `payment_status`, whose values the API documents
  ([order_RespOnly](https://docs.bigcommerce.com/openapi/management/orders.v2.yaml)):
  captured and paid are paid, void and void pending voided, and
  authorized, capture pending, additional action required, pending,
  declined and held for review unpaid. The statuses Refunded and Partially
  Refunded come first, as refunded and partially_refunded. An empty value
  means no payment was recorded, which is what an order made by hand or
  through the API gets: the status then decides, paid for Shipped,
  Partially Shipped, Awaiting Pickup, Awaiting Shipment, Completed,
  Awaiting Fulfillment and Disputed, unpaid for Pending, Cancelled,
  Declined, Awaiting Payment and Manual Verification Required. A cancelled
  order keeps its payment state, so a paid one stays paid and
  `is_cancelled` tells them apart. `fulfillment_status` is fulfilled for
  Shipped and Completed, partially_fulfilled for Partially Shipped and
  unfulfilled for the rest.
- **Customers.** A customer is an account (`customer_id` not 0) with an
  order the reports count. A guest has a NULL `customer_id` and no row.
  `customer_order_number` numbers only those orders, by `date_created`.
- **Order date.** `date_created` in `bigcommerce_timezone`.
- **Catalog.** A product is active when it is shown on the storefront and
  not disabled, otherwise a draft. Categories nest by their parent; a
  product's categories are the ones it is in now, with every category
  above them.

## Known differences from BigCommerce Analytics

Checked against the Orders and Customers reports of a sandbox store, the
numbers equal them:

- The Orders report's orders, units and revenue by year and day:
  `orders.order_count`, `order_lines.items_sold` and `orders.revenue`
  (total with tax and shipping, after discounts, in the store's currency
  at its fixed rate).
- The Customers report's customers and their total spent, for a customer
  with no partial refund.

Other numbers differ, as the model's descriptions say:

- **Statuses.** The reports count an order by its current status, and the
  package does the same: an order leaves a month's numbers when it is
  refunded in full or cancelled afterwards. A cancelled order has no
  `sales_events`, neither on the day placed nor on the day cancelled, as at
  WooCommerce, and `orders.net_total` is 0: cancelling refunds nothing, and
  the Orders report leaves the order out on every day.
- **Guests.** The Customers report counts only customers with an
  account, as does `customers`; a guest's orders are in `orders` with no
  customer and in the Orders report.
- **Partial refunds.** The reports do not subtract a partial refund:
  an order partially refunded counts in full, in the revenue and in a
  customer's total spent. `orders.net_total`, `customers.net_total` and
  `sales_events.net_revenue` subtract it.
- **Refunds of orders refunded in full.** A refund carries the flag of its
  order, and an order refunded in full (Refunded) is not in the reports,
  so `refunds.refunds_total` and `orders.refunded_amount` leave its refunds
  out: they are not all the money paid back. `orders.refunded_total` has
  them.
- **Average order value.** The Orders report's average is its revenue per
  order. `orders.average_order_value` is goods after discounts, without
  shipping and tax, over the orders: use `orders.revenue` over
  `orders.order_count` for the report's number.
- **Report day.** The reports date an order by the store's time zone at
  the time of the order (the fixed `raw_offset` where `dst_correction` is
  off, [Your store](#your-store)) and do not move it when the zone changes; the
  package uses the one zone of `bigcommerce_timezone`.
- **Customers' total spent.** The Customers report's total spent counts
  a customer's orders whole, before refunds and over all time, so it can
  exceed `customers.net_total`, which takes refunds off.

### Known limits

- Handling and gift-wrapping fees are in `orders.subtotal` and in no line;
  `order_lines_make_subtotal` warns on such an order.
- The order's discount without tax is taken from the order's totals for a
  store whose prices include tax; a line's own discount without tax comes
  from the line's amounts, and can differ by the cent the line's tax is
  rounded by.
- State and region fields hold the names as typed (New South Wales), not
  codes.
- An order archived in the store is deleted from every table, with its
  refunds and lines, and an order restored comes back.
- A change of the store's zone is not followed: dates are in one zone.
- A product, category or brand deleted while the export's `catalog_ids.json`
  is missing is not marked deleted: the export finds deletions by
  comparing its list with the last loaded run's, and confirms each one
  with a request for the id.
