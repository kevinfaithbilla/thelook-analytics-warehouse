#!/usr/bin/env python3
"""Turn the artifacts of the last dbt run into a Results section.

Everything reported here is measured, never estimated:
  * target/run_results.json  -> status counts, timings, bytes processed/billed
  * target/manifest.json     -> which relation each model built
  * BigQuery table metadata  -> row counts and storage size (API metadata
                                lookups, not queries, so they cost nothing)

Usage:
  python scripts/collect_results.py                  # print markdown
  python scripts/collect_results.py --update-readme  # also rewrite README section
  python scripts/collect_results.py --no-table-stats # skip BigQuery lookups
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
START, END = "<!-- RESULTS:START -->", "<!-- RESULTS:END -->"


def human_bytes(n: float | int | None) -> str:
    if n is None:
        return "–"
    n = float(n)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return f"{n:,.1f} {unit}" if unit != "B" else f"{int(n)} B"
        n /= 1024
    return f"{n:,.1f} TB"


def load(path: Path) -> dict:
    if not path.exists():
        sys.exit(f"{path} not found. Run `make build` (dbt build) first.")
    return json.loads(path.read_text())


def table_stats(manifest: dict) -> list[dict]:
    """Row count and size of every model, from BigQuery table metadata."""
    try:
        from google.cloud import bigquery
    except ImportError:
        return []
    client = bigquery.Client(project=os.environ.get("GCP_PROJECT_ID"))
    rows = []
    for node in manifest["nodes"].values():
        if node["resource_type"] != "model":
            continue
        ref = f'{node["database"]}.{node["schema"]}.{node["alias"]}'
        try:
            t = client.get_table(ref)
        except Exception as exc:  # table missing (e.g. failed upstream)
            rows.append({"model": node["name"], "relation": ref, "type": "missing", "error": str(exc)[:80]})
            continue
        rows.append({
            "model": node["name"],
            "layer": node["fqn"][1] if len(node["fqn"]) > 2 else "",
            "relation": ref,
            "type": t.table_type,
            "rows": t.num_rows if t.table_type == "TABLE" else None,
            "bytes": t.num_bytes if t.table_type == "TABLE" else None,
        })
    order = {"staging": 0, "intermediate": 1, "marts": 2}
    return sorted(rows, key=lambda r: (order.get(r.get("layer", ""), 9), r["model"]))


def build_report(run_results: dict, manifest: dict, with_tables: bool) -> tuple[str, dict]:
    results = run_results["results"]
    meta = run_results["metadata"]
    kinds = Counter()
    statuses = Counter()
    bytes_processed = bytes_billed = 0
    for r in results:
        kind = r["unique_id"].split(".")[0]
        kinds[kind] += 1
        statuses[(kind, r["status"])] += 1
        resp = r.get("adapter_response") or {}
        bytes_processed += resp.get("bytes_processed") or 0
        bytes_billed += resp.get("bytes_billed") or 0

    slowest = sorted(results, key=lambda r: r.get("execution_time") or 0, reverse=True)[:5]
    args = run_results.get("args", {})
    summary = {
        "generated_at": meta.get("generated_at"),
        "dbt_version": meta.get("dbt_version"),
        "command": args.get("which"),
        "target": args.get("target"),
        "elapsed_seconds": round(run_results.get("elapsed_time", 0), 1),
        "nodes": dict(kinds),
        "statuses": {f"{k}:{s}": n for (k, s), n in statuses.items()},
        "bytes_processed": bytes_processed,
        "bytes_billed": bytes_billed,
    }

    def count(kind: str, *wanted: str) -> int:
        return sum(n for (k, s), n in statuses.items() if k == kind and s in wanted)

    md = []
    md.append(f"_Measured from a real `dbt {summary['command']}` run on "
              f"{summary['generated_at'][:19].replace('T', ' ')} UTC "
              f"(dbt {summary['dbt_version']}, target `{summary['target']}`). "
              f"Regenerate with `make results`._\n")
    md.append("| Metric | Value |")
    md.append("|---|---|")
    md.append(f"| Wall-clock build time | {summary['elapsed_seconds']} s |")
    md.append(f"| Models built | {count('model', 'success')} of {kinds.get('model', 0)} |")
    md.append(f"| Data tests passed | {count('test', 'pass')} of {kinds.get('test', 0)} "
              f"(warn: {count('test', 'warn')}, fail: {count('test', 'fail')}, error: {count('test', 'error')}) |")
    if kinds.get("unit_test"):
        md.append(f"| Unit tests passed | {count('unit_test', 'pass', 'success')} of {kinds.get('unit_test', 0)} |")
    if bytes_processed or bytes_billed:  # BigQuery reports bytes; Snowflake does not
        md.append(f"| Bytes processed (all queries) | {human_bytes(bytes_processed)} |")
        md.append(f"| Bytes billed (all queries) | {human_bytes(bytes_billed)} |")
        md.append(f"| Share of 1 TB monthly free tier, per build | {bytes_billed / 1024**4 * 100:.3f}% |")
    md.append("")
    md.append("**Slowest steps**\n")
    md.append("| Node | Seconds |")
    md.append("|---|---|")
    for r in slowest:
        md.append(f"| `{r['unique_id'].split('.')[-1]}` | {round(r.get('execution_time') or 0, 1)} |")

    tables = table_stats(manifest) if with_tables else []
    if tables:
        summary["tables"] = tables
        md.append("")
        md.append("**Row counts and storage (BigQuery table metadata)**\n")
        md.append("| Model | Type | Rows | Size |")
        md.append("|---|---|---:|---:|")
        for t in tables:
            rows = f"{t['rows']:,}" if t.get("rows") is not None else "–"
            md.append(f"| `{t['model']}` | {t['type'].lower()} | {rows} | {human_bytes(t.get('bytes'))} |")
        total = sum(t.get("bytes") or 0 for t in tables)
        md.append(f"| **Total stored** | | | **{human_bytes(total)}** |")
    return "\n".join(md) + "\n", summary


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--target-dir", default="target")
    parser.add_argument("--update-readme", action="store_true")
    parser.add_argument("--no-table-stats", action="store_true")
    args = parser.parse_args()

    target = ROOT / args.target_dir
    run_results = load(target / "run_results.json")
    manifest = load(target / "manifest.json")
    md, summary = build_report(run_results, manifest, with_tables=not args.no_table_stats)

    docs = ROOT / "docs"
    docs.mkdir(exist_ok=True)
    (docs / "results.md").write_text("# Measured results\n\n" + md)
    (docs / "results.json").write_text(json.dumps(summary, indent=2, default=str))

    if args.update_readme and summary["command"] != "build":
        print(f"Last dbt command was `{summary['command']}`, not `build`; README left unchanged.",
              file=sys.stderr)
    elif args.update_readme:
        readme = ROOT / "README.md"
        text = readme.read_text()
        if START in text and END in text:
            text = re.sub(f"{re.escape(START)}.*?{re.escape(END)}",
                          lambda _: f"{START}\n{md}{END}", text, flags=re.S)
            readme.write_text(text)
    print(md)


if __name__ == "__main__":
    main()
