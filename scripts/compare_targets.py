#!/usr/bin/env python3
"""Side-by-side results of the same dbt project built on BigQuery and Snowflake.

Reads the artifacts of two real `dbt build` runs and queries both warehouses:

  target/bigquery/run_results.json   from: make build-bq-snapshot
  target/snowflake/run_results.json  from: make build-sf

For each target it reports build time, models built, tests passed and the
data each build scanned; then it runs the same check queries on the key
marts in both warehouses and flags any value that differs.

Every number comes from those artifacts or queries. Nothing is estimated.

Usage:
  python scripts/compare_targets.py                  # print markdown
  python scripts/compare_targets.py --update-readme  # also rewrite the README section
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections import Counter
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts" / "snowflake"))
START, END = "<!-- XWH:START -->", "<!-- XWH:END -->"

# (model, label, SQL expression). The same expression runs on both warehouses.
CHECKS = [
    ("fct_orders", "orders", "count(*)"),
    ("fct_orders", "net revenue ($)", "sum(net_revenue)"),
    ("fct_orders", "sum of hours_to_ship", "sum(hours_to_ship)"),
    ("fct_order_items", "order lines", "count(*)"),
    ("fct_order_items", "net margin ($)", "sum(net_margin_amount)"),
    ("fct_web_events", "web events", "count(*)"),
    ("int_web_sessions", "sessions", "count(*)"),
    ("int_web_sessions", "sum of session_duration_seconds", "sum(session_duration_seconds)"),
    ("int_web_sessions", "sessions whose first source is Email",
     "sum(case when traffic_source = 'Email' then 1 else 0 end)"),
    ("dim_customers", "customers", "count(*)"),
    ("dim_date", "days", "count(*)"),
    ("dim_date", "weekend days", "sum(case when is_weekend then 1 else 0 end)"),
    ("dim_date", "sum of iso_week", "sum(iso_week)"),
    ("dim_date", "Mondays named 'Monday'",
     "sum(case when day_name = 'Monday' and day_of_week = 2 then 1 else 0 end)"),
    ("mart_customer_lifetime_value", "purchasing customers", "count(*)"),
    ("mart_customer_lifetime_value", "lifetime net margin ($)", "sum(lifetime_net_margin)"),
    ("mart_customer_rfm", "Champions", "sum(case when rfm_segment = 'Champions' then 1 else 0 end)"),
    ("mart_cohort_retention", "cohort-month rows", "count(*)"),
    ("mart_cohort_retention", "sum of active_customers", "sum(active_customers)"),
    ("mart_conversion_funnel", "funnel rows", "count(*)"),
    ("mart_conversion_funnel", "purchase sessions", "sum(purchase_sessions)"),
    ("mart_product_performance", "products sold", "count(*)"),
    ("mart_product_performance", "units sold", "sum(units_sold)"),
    ("mart_category_performance_monthly", "category-month rows", "count(*)"),
]


def human_bytes(n) -> str:
    if n is None:
        return "–"
    n = float(n)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return f"{int(n)} B" if unit == "B" else f"{n:,.1f} {unit}"
        n /= 1024


def load_run(name: str) -> tuple[dict, dict]:
    base = ROOT / "target" / name
    rr, mf = base / "run_results.json", base / "manifest.json"
    if not rr.exists():
        sys.exit(f"{rr} not found. Run `make build-{'sf' if name == 'snowflake' else 'bq-snapshot'}` first.")
    return json.loads(rr.read_text()), json.loads(mf.read_text())


def run_summary(run_results: dict) -> dict:
    statuses = Counter()
    kinds = Counter()
    bytes_billed = 0
    starts = []
    for r in run_results["results"]:
        kind = r["unique_id"].split(".")[0]
        kinds[kind] += 1
        statuses[(kind, r["status"])] += 1
        bytes_billed += (r.get("adapter_response") or {}).get("bytes_billed") or 0
        for t in r.get("timing") or []:
            if t.get("started_at"):
                starts.append(t["started_at"])

    def n(kind, *ok):
        return sum(v for (k, s), v in statuses.items() if k == kind and s in ok)

    args = run_results.get("args", {})
    return {
        "generated_at": run_results["metadata"]["generated_at"],
        "completed_at": run_results["metadata"]["generated_at"],
        "started_at": min(starts) if starts else None,
        "dbt_version": run_results["metadata"]["dbt_version"],
        "target": args.get("target"),
        "vars": args.get("vars") or {},
        "elapsed_seconds": round(run_results.get("elapsed_time", 0), 1),
        "models": (n("model", "success"), kinds.get("model", 0)),
        "tests": (n("test", "pass"), kinds.get("test", 0)),
        "test_warn_fail_error": (n("test", "warn"), n("test", "fail"), n("test", "error")),
        "unit_tests": (n("unit_test", "pass", "success"), kinds.get("unit_test", 0)),
        "bytes_billed": bytes_billed,
    }


def bigquery_values(manifest: dict) -> dict:
    from google.cloud import bigquery
    client = bigquery.Client(project=os.environ.get("GCP_PROJECT_ID"), location="US")
    rel = {n["name"]: f"`{n['database']}.{n['schema']}.{n['alias']}`"
           for n in manifest["nodes"].values() if n["resource_type"] == "model"}
    values = {}
    for model, label, expr in CHECKS:
        row = list(client.query(f"select {expr} as v from {rel[model]}").result())[0]
        values[(model, label)] = row["v"]
    return values


def snowflake_values(manifest: dict, summary: dict) -> tuple[dict, dict]:
    from sf_connect import connect
    rel = {n["name"]: f"{n['database']}.{n['schema']}.{n['alias']}"
           for n in manifest["nodes"].values() if n["resource_type"] == "model"}
    values = {}
    with connect(role=os.environ.get("SNOWFLAKE_ROLE", "THELOOK_TRANSFORMER"), query_tag="thelook_compare") as conn:
        cur = conn.cursor()
        for model, label, expr in CHECKS:
            values[(model, label)] = cur.execute(f"select {expr} as v from {rel[model]}").fetchone()[0]
        # What the dbt build itself did: queries tagged thelook_dbt during the build window.
        db = os.environ.get("SNOWFLAKE_DATABASE", "THELOOK")
        stats = cur.execute(
            f"""
            select count(*), sum(bytes_scanned), round(sum(execution_time) / 1000, 1)
            from table({db}.information_schema.query_history_by_user(
                user_name => current_user(),
                end_time_range_start => %s::timestamp_ltz,
                end_time_range_end => dateadd(minute, 5, %s::timestamp_ltz),
                result_limit => 10000))
            where query_tag = 'thelook_dbt'
            """,
            (utc_text(summary["started_at"], -60), utc_text(summary["completed_at"], 0)),
        ).fetchone()
    return values, {"queries": stats[0], "bytes_scanned": stats[1], "execution_seconds": stats[2]}


def utc_text(iso: str, shift_seconds: int) -> str:
    """dbt ISO timestamp (UTC) -> 'YYYY-MM-DD HH:MM:SS' (the Snowflake session is in UTC)."""
    import datetime as dt
    t = dt.datetime.fromisoformat(iso.replace("Z", "+00:00")).astimezone(dt.timezone.utc)
    return (t + dt.timedelta(seconds=shift_seconds)).strftime("%Y-%m-%d %H:%M:%S")


def norm(v):
    if v is None:
        return None
    if isinstance(v, float):
        return Decimal(repr(v))
    return Decimal(v) if not isinstance(v, Decimal) else v


def fmt(v) -> str:
    if v is None:
        return "null"
    d = norm(v)
    if d == d.to_integral_value():
        return f"{int(d):,}"
    return f"{d:,.2f}"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--update-readme", action="store_true")
    args = parser.parse_args()

    bq_rr, bq_mf = load_run("bigquery")
    sf_rr, sf_mf = load_run("snowflake")
    bq, sf = run_summary(bq_rr), run_summary(sf_rr)

    if (bq["vars"] or {}).get("thelook_source") != "snapshot":
        print("WARNING: the BigQuery run did not use --vars '{thelook_source: snapshot}', so it read the live "
              "public data, not the snapshot loaded into Snowflake. Values may differ for that reason.",
              file=sys.stderr)

    bq_vals = bigquery_values(bq_mf)
    sf_vals, sf_stats = snowflake_values(sf_mf, sf)

    md = []
    md.append(f"_Measured from real `dbt build` runs: BigQuery on {bq['generated_at'][:19].replace('T', ' ')} UTC, "
              f"Snowflake on {sf['generated_at'][:19].replace('T', ' ')} UTC (dbt {sf['dbt_version']}), both reading "
              "the same frozen snapshot of theLook. Regenerate with `make compare`._\n")
    md.append("| | BigQuery (sandbox, on-demand) | Snowflake (X-SMALL warehouse) |")
    md.append("|---|---|---|")
    md.append(f"| dbt build wall-clock time | {bq['elapsed_seconds']} s | {sf['elapsed_seconds']} s |")
    md.append(f"| Models built | {bq['models'][0]} of {bq['models'][1]} | {sf['models'][0]} of {sf['models'][1]} |")
    md.append(f"| Data tests passed | {bq['tests'][0]} of {bq['tests'][1]} | {sf['tests'][0]} of {sf['tests'][1]} |")
    md.append(f"| Unit tests passed | {bq['unit_tests'][0]} of {bq['unit_tests'][1]} | "
              f"{sf['unit_tests'][0]} of {sf['unit_tests'][1]} |")
    md.append(f"| Data processed by the build | {human_bytes(bq['bytes_billed'])} billed | "
              f"{human_bytes(sf_stats['bytes_scanned'])} scanned |")
    md.append(f"| Warehouse queries (Snowflake) | – | {sf_stats['queries']:,} queries, "
              f"{sf_stats['execution_seconds']} s total execution |")
    load_file = ROOT / "docs" / "snowflake_load.json"
    if load_file.exists():
        load = json.loads(load_file.read_text())
        md.append("")
        md.append(f"**Source load: BigQuery snapshot → Snowflake RAW** (verified {load['verified_at_utc'][:16].replace('T', ' ')} UTC "
                  "by `scripts/snowflake/load_raw.py`: row count, sum of primary keys, min/max `created_at`)\n")
        md.append("| Table | BigQuery snapshot rows | Snowflake RAW rows | Key sum | created_at min/max | Match |")
        md.append("|---|---:|---:|:---:|:---:|:---:|")
        for t in load["tables"]:
            key_same = t["key_sum_bigquery"] == t["key_sum_snowflake"]
            ts_same = (t["created_at_min_bigquery"], t["created_at_max_bigquery"]) == \
                      (t["created_at_min_snowflake"], t["created_at_max_snowflake"])
            ts_cell = "n/a" if t["created_at_min_bigquery"] is None else ("same" if ts_same else "**differs**")
            md.append(f"| `{t['table']}` | {t['bigquery_snapshot_rows']:,} | {t['snowflake_rows']:,} | "
                      f"{'same' if key_same else '**differs**'} | {ts_cell} | {'yes' if t['match'] else '**no**'} |")
    md.append("")
    md.append("**Same models, same data: key mart values on both warehouses**\n")
    md.append("| Model | Check | BigQuery | Snowflake | Match |")
    md.append("|---|---|---:|---:|:---:|")
    mismatches = 0
    rows = []
    for model, label, _ in CHECKS:
        b, s = bq_vals[(model, label)], sf_vals[(model, label)]
        same = (b is None and s is None) or (b is not None and s is not None
                                             and abs(norm(b) - norm(s)) < Decimal("0.005"))
        mismatches += 0 if same else 1
        rows.append({"model": model, "check": label, "bigquery": str(b), "snowflake": str(s), "match": same})
        md.append(f"| `{model}` | {label} | {fmt(b)} | {fmt(s)} | {'yes' if same else '**no**'} |")
    md.append("")
    md.append(f"{len(CHECKS) - mismatches} of {len(CHECKS)} checks identical.")
    text = "\n".join(md) + "\n"

    (ROOT / "docs").mkdir(exist_ok=True)
    (ROOT / "docs" / "cross_warehouse_results.md").write_text("# BigQuery vs Snowflake: measured results\n\n" + text)
    (ROOT / "docs" / "cross_warehouse_results.json").write_text(json.dumps(
        {"bigquery": bq, "snowflake": {**sf, **sf_stats}, "checks": rows}, indent=2, default=str))

    if args.update_readme:
        readme = ROOT / "README.md"
        content = readme.read_text()
        if START in content and END in content:
            content = re.sub(f"{re.escape(START)}.*?{re.escape(END)}",
                             lambda _: f"{START}\n{text}{END}", content, flags=re.S)
            readme.write_text(content)
    print(text)
    sys.exit(1 if mismatches else 0)


if __name__ == "__main__":
    main()
