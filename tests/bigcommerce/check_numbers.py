# /// script
# dependencies = ["pyyaml"]
# ///
"""Ask the commerce model questions over tests/bigcommerce/fixture.sql and
compare the answers with numbers derived by hand from those rows.

Run from the repository root after loading the input tables and the
fixture into one database (the query parameter db) and building the
BigCommerce package over it in the store's time zone, Australia/Sydney
(the fixture's numbers are in it):

    clickhouse client --param_db=bigcommerce_input --multiquery < sources/bigcommerce/input.sql
    clickhouse client --param_db=bigcommerce_input --multiquery < tests/bigcommerce/fixture.sql
    dbt build --project-dir sources/bigcommerce --profiles-dir tests \
        --vars '{bigcommerce_input_database: bigcommerce_input, bigcommerce_timezone: Australia/Sydney}'
    OSSIE_CLICKHOUSE_TIME_ZONE=Australia/Sydney uv run tests/bigcommerce/check_numbers.py

$OSSIE_CLICKHOUSE_URL is the ClickHouse URL with the package's target
database, e.g. http://127.0.0.1:8123/dactopus. The model is asked in the
zone it was built in, $OSSIE_CLICKHOUSE_TIME_ZONE.

With --windows it asks about the retention windows instead
(window_cases), over tests/bigcommerce/fixture.sql and
tests/bigcommerce/windows.sql loaded into a database of their own, with no
row loaded later.

The questions, the numbers they must answer and how each is derived are in
tests/bigcommerce/questions.yaml; the orders of the fixture are described
at the top of fixture.sql.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
from ask_model import check, questions  # noqa: E402

MODEL = "entities/commerce.yaml"

if __name__ == "__main__":
    windows = sys.argv[1:] == ["--windows"]
    check(MODEL, questions("bigcommerce", windows))
