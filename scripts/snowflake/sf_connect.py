"""Snowflake connection with key-pair authentication, from environment variables.

Nothing secret is stored in the repo. Settings come from the environment
(the Makefile loads them from .env):

  SNOWFLAKE_ACCOUNT                 orgname-accountname   (required)
  SNOWFLAKE_PRIVATE_KEY_PATH        path to the .p8 key   (required, outside the repo)
  SNOWFLAKE_PRIVATE_KEY_PASSPHRASE  passphrase of the key (if it is encrypted)
  SNOWFLAKE_USER                    default THELOOK_SVC
  SNOWFLAKE_WAREHOUSE               default THELOOK_WH
  SNOWFLAKE_DATABASE                default THELOOK
"""
from __future__ import annotations

import os
import sys


def _private_key_der() -> bytes:
    from cryptography.hazmat.primitives import serialization

    path = os.environ.get("SNOWFLAKE_PRIVATE_KEY_PATH")
    if not path:
        sys.exit("Set SNOWFLAKE_PRIVATE_KEY_PATH (see scripts/snowflake/README.md).")
    path = os.path.expanduser(path)
    if not os.path.exists(path):
        sys.exit(f"Private key not found at {path}")
    passphrase = os.environ.get("SNOWFLAKE_PRIVATE_KEY_PASSPHRASE") or None
    with open(path, "rb") as fh:
        key = serialization.load_pem_private_key(
            fh.read(), password=passphrase.encode() if passphrase else None
        )
    return key.private_bytes(
        encoding=serialization.Encoding.DER,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )


def connect(role: str, schema: str | None = None, query_tag: str = "thelook_scripts"):
    import snowflake.connector

    account = os.environ.get("SNOWFLAKE_ACCOUNT")
    if not account:
        sys.exit("Set SNOWFLAKE_ACCOUNT (orgname-accountname) in .env.")
    return snowflake.connector.connect(
        account=account,
        user=os.environ.get("SNOWFLAKE_USER", "THELOOK_SVC"),
        private_key=_private_key_der(),
        role=role,
        warehouse=os.environ.get("SNOWFLAKE_WAREHOUSE", "THELOOK_WH"),
        database=os.environ.get("SNOWFLAKE_DATABASE", "THELOOK"),
        schema=schema,
        session_parameters={
            "QUERY_TAG": query_tag,
            # Timestamps are stored as TIMESTAMP_NTZ in UTC; keep the session in UTC too.
            "TIMEZONE": "UTC",
        },
    )
