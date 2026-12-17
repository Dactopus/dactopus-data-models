{# The latest version of each row of an input table (input.sql): the
   greatest version time, and of two loads of the same version the later.
   Sorted by the key first: the key is the table's sorting key (input.sql),
   so ClickHouse reads the parts in that order, merges them as a stream and
   picks each key's first row as it goes, so this pass's memory does not
   grow with the table. Sorted by version first, the whole table with all
   its columns is sorted in memory. The key therefore names the sorting
   key's columns even where fewer identify a row: `order_id, id` for
   refunds. A table with another sorting key gives the same rows, sorted in
   memory. `version` is None for a table whose rows have none: the later
   load wins. `where` filters whole keys before the sort, so a run sorts
   only them: it may read the key's columns and nothing a later version can
   change (a condition on a customer_id would pick an order's old version
   where its latest is another customer's); a condition on the latest
   version goes after the macro. `select` names the columns to read, for a
   pass that needs a few of them. #}
{% macro bigcommerce_latest(table, key, version='date_modified', where='true', select='*') -%}
(SELECT {{ select }} FROM {{ source('bigcommerce_raw', table) }} WHERE {{ where }}
 ORDER BY {{ key }}{% if version and version not in key.replace(' ', '').split(',') %}, {{ version }} DESC{% endif %}, loaded_at DESC LIMIT 1 BY {{ key }})
{%- endmacro %}

{# Settings every model's query ends with. join_use_nulls = 0: a LEFT
   JOIN without a match fills the joined columns with their type's default,
   0 for an amount and NULL for a Nullable column, which the models count
   on (an order without lines, a refund without items); a server or
   profile that sets 1 would make the amounts NULL. The insert settings are
   on the INSERT, as +query_settings in dbt_project.yml. #}
{% macro bigcommerce_query_settings() -%}
SETTINGS join_use_nulls = 0
{%- endmacro %}

{# Whether the store's Orders report counts an order of this status: the
   statuses that follow payment and are not a refund in full, a cancellation
   or a dispute: Shipped, Partially Shipped, Awaiting Pickup, Awaiting
   Shipment, Completed, Awaiting Fulfillment and Partially Refunded. It
   reads the order's current status, so a refunded order drops out of the
   month it was placed in. Checked on a sandbox store by an order of each
   status (README.md). #}
{% macro bigcommerce_in_sales_reports(status_id) -%}
toBool({{ status_id }} IN (2, 3, 8, 9, 10, 11, 14))
{%- endmacro %}

{# An order is no order of ours when its latest version is archived
   (is_deleted) or is an abandoned checkout (status 0, Incomplete). #}
{% macro bigcommerce_is_order() -%}
(NOT is_deleted AND status_id != 0)
{%- endmacro %}

{# The rate that turns an amount in the currency the customer paid in
   into the store's: store_default_to_transactional_exchange_rate, which is
   0.65 for AUD paid in USD. A store without Multi-Currency has no such
   field: 1. `rate` is a column of the relation the amount is in. #}
{% macro bigcommerce_rate(rate='store_default_to_transactional_exchange_rate') -%}
toDecimal64(if(ifNull({{ rate }}, toDecimal64(1, 10)) > 0, ifNull({{ rate }}, toDecimal64(1, 10)), toDecimal64(1, 10)), 10)
{%- endmacro %}

{# An amount of the order in the store's currency, to eight decimals: the
   amount divided by the order's rate (bigcommerce_rate, the column `rate`
   of the order `o` the model reads it from). Ten decimals first, as the
   rate has ten and the quotient takes the dividend's. #}
{% macro bigcommerce_money(amount, rate='o.rate') -%}
toDecimal128(round(toDecimal128({{ amount }}, 10) / {{ rate }}, 8), 8)
{%- endmacro %}

{# The currency the amounts are converted to: the store's, else the one the
   order was paid in, for a store without Multi-Currency. #}
{% macro bigcommerce_currency() -%}
ifNull(store_default_currency_code, default_currency_code)
{%- endmacro %}

{# Keys of an input table loaded since an incremental run's window start:
   the latest load this model has seen minus the lookback. Load time, not
   version time: a row delivered late, by a loader catching up or a
   backfill, carries an old date_modified but a new loaded_at. An empty
   model rereads everything: its max() is 1970-01-01, and DateTime64 goes
   below it without wrapping. #}
{% macro bigcommerce_loaded_since(table, key='id') -%}
(SELECT {{ key }} FROM {{ source('bigcommerce_raw', table) }}
 WHERE loaded_at >= (SELECT max(loaded_at) - INTERVAL {{ var('bigcommerce_lookback_days') }} DAY FROM {{ this }}))
{%- endmacro %}

{# The orders of which any input row was loaded since the window start of
   the model being built: the order, its products, address and coupons, its
   refunds and their items. A refund has no row of its own for an order
   that is only changed, so the order comes from whichever table was
   loaded. #}
{% macro bigcommerce_changed_orders() -%}
(SELECT id FROM {{ bigcommerce_loaded_since('orders', 'id') }}
 UNION ALL SELECT order_id FROM {{ bigcommerce_loaded_since('order_lines', 'order_id') }}
 UNION ALL SELECT order_id FROM {{ bigcommerce_loaded_since('order_shipping_addresses', 'order_id') }}
 UNION ALL SELECT order_id FROM {{ bigcommerce_loaded_since('order_coupons', 'order_id') }}
 UNION ALL SELECT order_id FROM {{ bigcommerce_loaded_since('refunds', 'order_id') }}
 UNION ALL SELECT order_id FROM {{ bigcommerce_loaded_since('refund_items', 'order_id') }})
{%- endmacro %}

{# Pre-hook of an incremental run: the rows of an order that is no longer
   an order. delete+insert replaces the rows of the keys the run inserts;
   an order archived since the last run is left out of the model, so none
   of its keys is inserted and its old rows would stay. Only the orders the
   run reads can have changed, and a full refresh builds the table without
   them. It runs before the model, so the window it reads is the model's
   (the run has not yet moved the table's latest load), and the archived
   order's customer, whose orders the model renumbers, is read from the
   archived version of the order, which keeps it. `column` is the table's
   order id. #}
{% macro bigcommerce_delete_removed(column='order_id') -%}
{%- if is_incremental() -%}
DELETE FROM {{ this }} WHERE {{ column }} IN (
    SELECT id FROM {{ bigcommerce_latest('orders', 'id', where='id IN ' ~ bigcommerce_changed_orders(), select='id, status_id, is_deleted') }}
    WHERE NOT {{ bigcommerce_is_order() }})
{%- else -%}
SELECT 1
{%- endif -%}
{%- endmacro %}

{# The label of the store, which every row carries as source_id:
   the variable bigcommerce_source_id, 1 to 64 of a-z, 0-9 and _. Tables of
   several deployments add up and join by it. A view over a built table
   passes on that table's. #}
{% macro bigcommerce_source_id() -%}
{%- set label = var('bigcommerce_source_id') | string -%}
{%- set allowed = 'abcdefghijklmnopqrstuvwxyz0123456789_' -%}
{%- set other = [] -%}
{%- for c in label -%}
{%- if c not in allowed -%}{%- do other.append(c) -%}{%- endif -%}
{%- endfor -%}
{%- if not label or label | length > 64 or other -%}
{{ exceptions.raise_compiler_error("bigcommerce_source_id must be 1 to 64 characters of a-z, 0-9 and _, not '" ~ label ~ "'") }}
{%- endif -%}
CAST('{{ label }}' AS LowCardinality(String))
{%- endmacro %}

{# Every row carries the label of this build. A table built under another
   bigcommerce_source_id and then run on incrementally holds both. #}
{% test bigcommerce_one_source_id(model, column_name) -%}
SELECT 1 FROM (
    SELECT throwIf(count() > 0, '{{ model }} holds rows of a source_id other than {{ var("bigcommerce_source_id") }}: run dbt build --full-refresh once after changing bigcommerce_source_id') AS other
    FROM {{ model }}
    WHERE {{ column_name }} != {{ bigcommerce_source_id() }}
)
WHERE other != 0
{%- endtest %}

{# Rows that repeat a key of several columns: the test of such a key. #}
{% test bigcommerce_unique_key(model, columns) -%}
SELECT {{ columns | join(', ') }}, count() AS rows
FROM {{ model }}
GROUP BY {{ columns | join(', ') }}
HAVING rows > 1
{%- endtest %}
