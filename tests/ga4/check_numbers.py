"""Ask the web_analytics model questions over tests/ga4/fixture.sql and compare
the answers with numbers derived by hand from those rows.

Run from the repository root after loading the fixture (the query parameter
db names the input database, as in .github/workflows/ci.yml) and building
the GA4 package; $OSSIE_CLICKHOUSE_URL is the ClickHouse URL with the
package's target database, e.g. http://127.0.0.1:8123/dactopus:

    python3 tests/ga4/check_numbers.py

Sessions in the fixture: u1.100, u1.200, u2.300, u3.400, u5.300 (u4's events
have no session id). Purchases: T1 (sent twice, counts once), two without a
transaction id in u2.300, T9 without a value in u3.400, T4 outside any
session.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
from ask_model import check  # noqa: E402

MODEL = "entities/web_analytics.yaml"

CASES = [
    # 5 sessions; engaged: u1.100 ('1') and u1.200 (1); with a purchase:
    # u1.100, u2.300, u3.400; users u1, u2, u3, u5 (u4 has no session), of
    # whom u1, u2, u3 bought.
    (["-m", "sessions.session_count", "-m", "sessions.engaged_sessions",
      "-m", "sessions.engagement_rate", "-m", "sessions.users",
      "-m", "sessions.session_conversion_rate", "-m", "sessions.user_conversion_rate"],
     [{"sessions.session_count": 5, "sessions.engaged_sessions": 2, "sessions.engagement_rate": 0.4,
       "sessions.users": 4, "sessions.session_conversion_rate": 0.6,
       "sessions.user_conversion_rate": 0.75}]),
    # Purchases: T1 once + 2 in u2.300 + T9 + T4 = 5. Revenue 100 + 50 + 30
    # + 20 = 200, T9 has none; average over the 4 with a value = 50.
    (["-m", "purchases.purchase_count", "-m", "purchases.gross_purchase_revenue",
      "-m", "purchases.gross_purchase_revenue_usd", "-m", "purchases.average_gross_purchase_revenue"],
     [{"purchases.purchase_count": 5, "purchases.gross_purchase_revenue": 200,
       "purchases.gross_purchase_revenue_usd": 220, "purchases.average_gross_purchase_revenue": 50}]),
    # The last-click record wins (u1.100 newsletter, not google); old exports
    # take the session's first source (u1.200 google/organic, u2.300
    # google/cpc); none at all is (not set) (u3.400, u5.300).
    (["-m", "sessions.session_count", "-d", "sessions.source", "-o", "sessions.source"],
     [{"source": "(not set)", "sessions.session_count": 2},
      {"source": "google", "sessions.session_count": 2},
      {"source": "newsletter", "sessions.session_count": 1}]),
    # T9 has no value: (not set) has no revenue. T4 has no session, so no
    # source either.
    (["-m", "purchases.gross_purchase_revenue", "-d", "sessions.source_medium",
      "-o", "sessions.source_medium"],
     [{"source_medium": "(not set) / (not set)", "purchases.gross_purchase_revenue": None},
      {"source_medium": "google / cpc", "purchases.gross_purchase_revenue": 80},
      {"source_medium": "newsletter / email", "purchases.gross_purchase_revenue": 100},
      {"source_medium": None, "purchases.gross_purchase_revenue": 20}]),
    # Two currencies: EUR is T1 100 + u2.300's 50 + 30 = 180 over 3
    # purchases, GBP is T4 20; T9 has neither value nor currency. The total
    # of 200 above adds both, which is why the model breaks revenue down by
    # currency.
    (["-m", "purchases.purchase_count", "-m", "purchases.gross_purchase_revenue",
      "-d", "purchases.currency", "-o", "purchases.currency"],
     [{"currency": "EUR", "purchases.purchase_count": 3, "purchases.gross_purchase_revenue": 180},
      {"currency": "GBP", "purchases.purchase_count": 1, "purchases.gross_purchase_revenue": 20},
      {"currency": None, "purchases.purchase_count": 1, "purchases.gross_purchase_revenue": None}]),
    # u1.200 crosses midnight and belongs to March 1.
    (["-m", "sessions.session_count", "-d", "sessions.session_date", "-o", "sessions.session_date"],
     [{"session_date": "2025-03-01", "sessions.session_count": 2},
      {"session_date": "2025-03-02", "sessions.session_count": 3}]),
    (["-m", "purchases.purchase_count", "-d", "purchases.purchase_date",
      "-o", "purchases.purchase_date"],
     [{"purchase_date": "2025-03-01", "purchases.purchase_count": 1},
      {"purchase_date": "2025-03-02", "purchases.purchase_count": 4}]),
    # 18 events, u4's included; 6 page_view events, but 5 page views in
    # sessions: u4's is in no session.
    (["-m", "events.event_count"],
     [{"events.event_count": 18}]),
    (["-m", "events.event_count", "-f", "events.event_name = 'page_view'"],
     [{"events.event_count": 6}]),
    (["-m", "sessions.page_view_count"],
     [{"sessions.page_view_count": 5}]),
    # Page views and revenue by source and medium meet on the dimension: a
    # group is in one of the two facts only. google / organic (u1.200) has a
    # page view and no purchase, so 0 purchases, 0 revenue; the metrics say
    # what no rows is worth. T4 has no session, so no page view: 0. The
    # group of u3.400 and u5.300 has purchase T9 without a value: no value,
    # not 0.
    (["-m", "sessions.page_view_count", "-m", "purchases.purchase_count",
      "-m", "purchases.gross_purchase_revenue", "-m", "purchases.gross_purchase_revenue_usd",
      "-d", "sessions.source_medium", "-o", "sessions.source_medium"],
     [{"source_medium": "(not set) / (not set)", "sessions.page_view_count": 1,
       "purchases.purchase_count": 1, "purchases.gross_purchase_revenue": None,
       "purchases.gross_purchase_revenue_usd": None},
      {"source_medium": "google / cpc", "sessions.page_view_count": 1,
       "purchases.purchase_count": 2, "purchases.gross_purchase_revenue": 80,
       "purchases.gross_purchase_revenue_usd": 88},
      {"source_medium": "google / organic", "sessions.page_view_count": 1,
       "purchases.purchase_count": 0, "purchases.gross_purchase_revenue": 0,
       "purchases.gross_purchase_revenue_usd": 0},
      {"source_medium": "newsletter / email", "sessions.page_view_count": 2,
       "purchases.purchase_count": 1, "purchases.gross_purchase_revenue": 100,
       "purchases.gross_purchase_revenue_usd": 110},
      {"source_medium": None, "sessions.page_view_count": 0,
       "purchases.purchase_count": 1, "purchases.gross_purchase_revenue": 20,
       "purchases.gross_purchase_revenue_usd": 22}]),
    # A condition on one part: GBP is T4's 20; no purchase is in JPY, so its
    # revenue is 0, in the site's currency and in dollars; T9, the one
    # purchase with no currency, has no value, so none.
    (["-m", "purchases.gross_purchase_revenue FILTER (WHERE purchases.currency = 'GBP') AS gbp",
      "-m", "purchases.gross_purchase_revenue FILTER (WHERE purchases.currency = 'JPY') AS jpy",
      "-m", "purchases.gross_purchase_revenue_usd FILTER (WHERE purchases.currency = 'JPY') AS jpy_usd",
      "-m", "purchases.gross_purchase_revenue FILTER (WHERE purchases.currency IS NULL) AS no_currency"],
     [{"gbp": 20, "jpy": 0, "jpy_usd": 0, "no_currency": None}]),
    # A filter that keeps no session: no purchase either, no page view, no
    # revenue: 0, not no value.
    (["-m", "purchases.purchase_count", "-m", "purchases.gross_purchase_revenue",
      "-m", "purchases.gross_purchase_revenue_usd", "-m", "sessions.page_view_count",
      "-f", "sessions.source = 'no_such_source'"],
     [{"purchases.purchase_count": 0, "purchases.gross_purchase_revenue": 0,
       "purchases.gross_purchase_revenue_usd": 0, "sessions.page_view_count": 0}]),
]


if __name__ == "__main__":
    check(MODEL, CASES)
