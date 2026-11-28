#!/usr/bin/env python3
"""Smoke test: connect to Snowflake with the key pair and print who we are.

  python scripts/snowflake/check_connection.py
"""
from __future__ import annotations

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sf_connect import connect  # noqa: E402

for role in (os.environ.get("SNOWFLAKE_LOADER_ROLE", "THELOOK_LOADER"),
             os.environ.get("SNOWFLAKE_ROLE", "THELOOK_TRANSFORMER")):
    with connect(role=role) as conn:
        row = conn.cursor().execute(
            "select current_account(), current_user(), current_role(), "
            "current_warehouse(), current_database(), current_version()"
        ).fetchone()
        print(f"OK  account={row[0]} user={row[1]} role={row[2]} "
              f"warehouse={row[3]} database={row[4]} snowflake={row[5]}")
