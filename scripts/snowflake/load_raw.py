#!/usr/bin/env python3
"""Copy theLook from BigQuery into Snowflake RAW, and prove the copy is exact.

Steps
  1. SNAPSHOT  Freeze the public tables into your own BigQuery dataset
               (<GCP_PROJECT_ID>.thelook_raw) with CREATE TABLE AS SELECT.
               theLook keeps growing; a frozen copy lets both warehouses
               build from identical rows. Works in the BigQuery sandbox
               (DDL is allowed, only DML is not). Only the columns the dbt
               models read are copied, so names/emails/addresses never leave
               BigQuery.
  2. EXTRACT   Read each snapshot table with the BigQuery Python client
               (Storage Read API when available, else the REST API) into
               Parquet files in data/snowflake_load/. No GCS bucket needed.
  3. LOAD      CREATE OR REPLACE each table in Snowflake RAW, PUT the Parquet
               file to the internal stage RAW.LOAD_STAGE, COPY INTO the table.
  4. VERIFY    For every table compare, between the BigQuery snapshot and
               Snowflake: row count, sum of the primary key, and min/max of
               created_at (to the microsecond). Prints a comparison table,
               writes docs/snowflake_load.json, exits 1 on any mismatch.

Usage (from the repo root, with .env filled in):
  python scripts/snowflake/load_raw.py                  # all four steps
  python scripts/snowflake/load_raw.py --skip-snapshot  # reuse the existing BigQuery snapshot
  python scripts/snowflake/load_raw.py --verify-only    # just re-run the comparison
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from sf_connect import connect  # noqa: E402

PUBLIC = "bigquery-public-data.thelook_ecommerce"
DATA_DIR = ROOT / "data" / "snowflake_load"
MAX_BYTES_BILLED = 10 * 1024**3  # 10 GB cap per BigQuery query

# Columns each staging model reads (models/staging/thelook/*.sql).
# key = primary key used in the checksum; ts = timestamp checked for min/max.
TABLES: dict[str, dict] = {
    "orders": {
        "key": "order_id", "ts": "created_at",
        "columns": ["order_id", "user_id", "status", "created_at", "shipped_at",
                    "delivered_at", "returned_at", "num_of_item"],
    },
    "order_items": {
        "key": "id", "ts": "created_at",
        "columns": ["id", "order_id", "user_id", "product_id", "inventory_item_id", "status",
                    "created_at", "shipped_at", "delivered_at", "returned_at", "sale_price"],
    },
    "products": {
        "key": "id", "ts": None,
        "columns": ["id", "name", "brand", "category", "department", "sku",
                    "retail_price", "cost", "distribution_center_id"],
    },
    "users": {
        "key": "id", "ts": "created_at",
        "columns": ["id", "age", "gender", "city", "state", "postal_code", "country",
                    "latitude", "longitude", "traffic_source", "created_at"],
    },
    "events": {
        "key": "id", "ts": "created_at",
        "columns": ["id", "user_id", "session_id", "sequence_number", "created_at", "event_type",
                    "uri", "traffic_source", "browser", "city", "state"],
    },
    "inventory_items": {
        "key": "id", "ts": "created_at",
        "columns": ["id", "product_id", "created_at", "sold_at", "cost",
                    "product_distribution_center_id"],
    },
    "distribution_centers": {
        "key": "id", "ts": None,
        "columns": ["id", "name", "latitude", "longitude"],
    },
}

# BigQuery type -> Snowflake type. Timestamps become TIMESTAMP_NTZ holding UTC:
# BigQuery TIMESTAMP is an absolute UTC instant, and NTZ (unlike LTZ) never
# shifts with the session time zone, so CAST(ts AS DATE) gives the same day
# on both warehouses.
TYPE_MAP = {
    "INTEGER": "NUMBER(38,0)", "INT64": "NUMBER(38,0)",
    "FLOAT": "FLOAT", "FLOAT64": "FLOAT",
    "NUMERIC": "NUMBER(38,9)", "BIGNUMERIC": "NUMBER(38,9)",
    "STRING": "VARCHAR",
    "BOOLEAN": "BOOLEAN", "BOOL": "BOOLEAN",
    "TIMESTAMP": "TIMESTAMP_NTZ(6)", "DATETIME": "TIMESTAMP_NTZ(6)",
    "DATE": "DATE",
}


def log(msg: str) -> None:
    print(f"[{dt.datetime.now():%H:%M:%S}] {msg}", flush=True)


def env(name: str, default: str | None = None) -> str:
    value = os.environ.get(name, default)
    if not value:
        sys.exit(f"Set {name} in .env")
    return value


# --------------------------------------------------------------------------
# BigQuery
# --------------------------------------------------------------------------
def bq_client():
    from google.cloud import bigquery
    return bigquery.Client(project=env("GCP_PROJECT_ID"), location="US")


def bq_job_config():
    from google.cloud import bigquery
    return bigquery.QueryJobConfig(maximum_bytes_billed=MAX_BYTES_BILLED)


def snapshot(client, dataset: str, tables: list[str]) -> None:
    from google.cloud import bigquery
    ds = bigquery.Dataset(f"{client.project}.{dataset}")
    ds.location = "US"
    ds.description = "Frozen copy of bigquery-public-data.thelook_ecommerce (load_raw.py)"
    client.create_dataset(ds, exists_ok=True)
    for name in tables:
        cols = ", ".join(TABLES[name]["columns"])
        sql = (f"create or replace table `{client.project}.{dataset}.{name}` as "
               f"select {cols} from `{PUBLIC}.{name}`")
        job = client.query(sql, job_config=bq_job_config())
        job.result()
        table = client.get_table(f"{client.project}.{dataset}.{name}")
        log(f"snapshot  {name:<22} {table.num_rows:>12,} rows  "
            f"({(job.total_bytes_billed or 0) / 1024**2:,.1f} MB billed)")


def extract(client, dataset: str, name: str) -> tuple[Path, int, list]:
    import pyarrow as pa
    import pyarrow.parquet as pq

    table_ref = client.get_table(f"{client.project}.{dataset}.{name}")
    rows = client.list_rows(table_ref)
    t0 = time.time()
    try:
        arrow = rows.to_arrow(create_bqstorage_client=True)
        api = "Storage Read API"
    except Exception as exc:  # e.g. Storage API not permitted -> plain REST paging
        log(f"extract   {name}: Storage Read API unavailable ({str(exc)[:80]}); using REST")
        arrow = client.list_rows(table_ref).to_arrow(create_bqstorage_client=False)
        api = "REST API"

    # tz-aware UTC timestamps -> naive timestamps holding the same UTC values.
    columns = []
    for field in arrow.schema:
        col = arrow[field.name]
        if pa.types.is_timestamp(field.type) and field.type.tz is not None:
            col = col.cast(pa.timestamp("us"))
        columns.append(col)
    arrow = pa.table(columns, names=arrow.schema.names)

    DATA_DIR.mkdir(parents=True, exist_ok=True)
    path = DATA_DIR / f"{name}.parquet"
    pq.write_table(arrow, path, compression="snappy")
    log(f"extract   {name:<22} {arrow.num_rows:>12,} rows  "
        f"{path.stat().st_size / 1024**2:,.1f} MB parquet  ({api}, {time.time() - t0:.0f}s)")
    return path, arrow.num_rows, table_ref.schema


# --------------------------------------------------------------------------
# Snowflake
# --------------------------------------------------------------------------
def load(cur, schema: str, name: str, path: Path, bq_schema: list) -> int:
    cols = ",\n    ".join(f"{f.name} {TYPE_MAP[f.field_type]}" for f in bq_schema)
    cur.execute(f"create or replace table {schema}.{name} (\n    {cols}\n)")
    stage = f"@{schema}.load_stage/{name}/"
    cur.execute(f"remove {stage}")
    cur.execute(f"put 'file://{path.as_posix()}' {stage} auto_compress = false overwrite = true")
    cur.execute(
        f"copy into {schema}.{name} from {stage} "
        "file_format = (type = parquet use_logical_type = true) "
        "match_by_column_name = case_insensitive "
        "on_error = abort_statement purge = true"
    )
    # COPY returns one row per file: (file, status, rows_parsed, rows_loaded, ...)
    loaded = sum(row[3] for row in cur.fetchall())
    log(f"load      {name:<22} {loaded:>12,} rows  (PUT + COPY INTO {schema}.{name.upper()})")
    return loaded


# --------------------------------------------------------------------------
# Verify
# --------------------------------------------------------------------------
def checksum_sql(table: str, name: str) -> str:
    spec = TABLES[name]
    ts = spec["ts"]
    ts_cols = f", min({ts}) as ts_min, max({ts}) as ts_max" if ts else ", null as ts_min, null as ts_max"
    return f"select count(*) as n, sum({spec['key']}) as key_sum{ts_cols} from {table}"


def fmt_ts(value) -> str | None:
    if value is None:
        return None
    if value.tzinfo is not None:  # BigQuery returns tz-aware UTC datetimes
        value = value.astimezone(dt.timezone.utc).replace(tzinfo=None)
    return value.strftime("%Y-%m-%d %H:%M:%S.%f")


def verify(bq, dataset: str, cur, schema: str, tables: list[str],
           parquet_rows: dict[str, int], loaded_rows: dict[str, int]) -> bool:
    results = []
    all_ok = True
    for name in tables:
        b = list(bq.query(checksum_sql(f"`{bq.project}.{dataset}.{name}`", name),
                          job_config=bq_job_config()).result())[0]
        s = cur.execute(checksum_sql(f"{schema}.{name}", name)).fetchone()
        public_now = bq.get_table(f"{PUBLIC}.{name}").num_rows  # metadata lookup, free
        row = {
            "table": name,
            "bigquery_snapshot_rows": b["n"],
            "parquet_rows": parquet_rows.get(name),
            "snowflake_copy_rows_loaded": loaded_rows.get(name),
            "snowflake_rows": s[0],
            "key_sum_bigquery": int(b["key_sum"]),
            "key_sum_snowflake": int(s[1]),
            "created_at_min_bigquery": fmt_ts(b["ts_min"]),
            "created_at_min_snowflake": fmt_ts(s[2]),
            "created_at_max_bigquery": fmt_ts(b["ts_max"]),
            "created_at_max_snowflake": fmt_ts(s[3]),
            "bigquery_public_rows_now": public_now,
        }
        row["match"] = (
            row["bigquery_snapshot_rows"] == row["snowflake_rows"]
            and row["key_sum_bigquery"] == row["key_sum_snowflake"]
            and row["created_at_min_bigquery"] == row["created_at_min_snowflake"]
            and row["created_at_max_bigquery"] == row["created_at_max_snowflake"]
            and (row["parquet_rows"] in (None, row["snowflake_rows"]))
            and (row["snowflake_copy_rows_loaded"] in (None, row["snowflake_rows"]))
        )
        all_ok &= row["match"]
        results.append(row)

    header = f"{'table':<22}{'BigQuery snapshot':>19}{'Snowflake RAW':>15}{'key sum':>9}{'min/max ts':>12}{'match':>7}"
    print("\n" + header + "\n" + "-" * len(header))
    for r in results:
        key_ok = "same" if r["key_sum_bigquery"] == r["key_sum_snowflake"] else "DIFF"
        ts_ok = ("n/a" if r["created_at_min_bigquery"] is None else
                 "same" if (r["created_at_min_bigquery"], r["created_at_max_bigquery"]) ==
                           (r["created_at_min_snowflake"], r["created_at_max_snowflake"]) else "DIFF")
        print(f"{r['table']:<22}{r['bigquery_snapshot_rows']:>19,}{r['snowflake_rows']:>15,}"
              f"{key_ok:>9}{ts_ok:>12}{'YES' if r['match'] else 'NO':>7}")
    print()

    out = {
        "verified_at_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "bigquery_snapshot": f"{bq.project}.{dataset}",
        "snowflake_schema": f"{os.environ.get('SNOWFLAKE_DATABASE', 'THELOOK')}.{schema}",
        "all_match": all_ok,
        "tables": results,
    }
    docs = ROOT / "docs"
    docs.mkdir(exist_ok=True)
    (docs / "snowflake_load.json").write_text(json.dumps(out, indent=2))
    log(f"wrote docs/snowflake_load.json  (all tables match: {all_ok})")
    return all_ok


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--tables", nargs="+", choices=list(TABLES), default=list(TABLES))
    parser.add_argument("--skip-snapshot", action="store_true", help="reuse the existing BigQuery snapshot")
    parser.add_argument("--verify-only", action="store_true", help="only compare BigQuery snapshot vs Snowflake")
    args = parser.parse_args()

    dataset = os.environ.get("BQ_SNAPSHOT_DATASET", "thelook_raw")
    schema = os.environ.get("SNOWFLAKE_RAW_SCHEMA", "RAW")
    role = os.environ.get("SNOWFLAKE_LOADER_ROLE", "THELOOK_LOADER")

    bq = bq_client()
    started = time.time()
    parquet_rows: dict[str, int] = {}
    loaded_rows: dict[str, int] = {}

    with connect(role=role, schema=schema, query_tag="thelook_loader") as conn:
        cur = conn.cursor()
        if not args.verify_only:
            if not args.skip_snapshot:
                log(f"1/4 snapshot {PUBLIC} -> {bq.project}.{dataset}")
                snapshot(bq, dataset, args.tables)
            log(f"2/4 extract to {DATA_DIR.relative_to(ROOT)}/ and 3/4 load into Snowflake {schema}")
            for name in args.tables:
                path, n, bq_schema = extract(bq, dataset, name)
                parquet_rows[name] = n
                loaded_rows[name] = load(cur, schema, name, path, bq_schema)
        log("4/4 verify BigQuery snapshot vs Snowflake")
        ok = verify(bq, dataset, cur, schema, args.tables, parquet_rows, loaded_rows)

    log(f"done in {time.time() - started:.0f}s")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
