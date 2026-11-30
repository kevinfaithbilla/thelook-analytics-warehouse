# Snowflake setup (second dbt target)

The same dbt project builds on BigQuery and Snowflake. This folder sets up
Snowflake, loads theLook into it, and checks the copy is exact.

| File | Run where | What it does |
|---|---|---|
| `setup.sql` | Snowsight worksheet (once) | Warehouse, database, `RAW` schema, stage, two roles, service user, resource monitor |
| `register_key.sql` | Snowsight worksheet (once) | Registers the service user's **public** key |
| `check_connection.py` | Terminal (`make sf-check`) | Connects with the key pair, prints user/role/warehouse |
| `load_raw.py` | Terminal (`make sf-load`) | BigQuery snapshot → Parquet → `PUT` + `COPY INTO` → verified |
| `usage.sql` | Snowsight worksheet (any time) | Credits actually billed, from `ACCOUNT_USAGE` |
| `teardown.sql` | Snowsight worksheet (end of trial) | Drops everything `setup.sql` created |

## Security model

* **Key-pair authentication.** dbt and the scripts sign in as `THELOOK_SVC`,
  a `TYPE = SERVICE` user: it has no password and cannot open Snowsight, only
  authenticate with an RSA key. Your own login (password + MFA) stays for
  Snowsight.
* **The private key never enters the repo.** It lives in
  `~/.snowflake/keys/`, is encrypted with a passphrase, and only its *path*
  goes in `.env` (git-ignored). `*.p8`, `*.pem`, `*.key` are git-ignored too.
  CI writes it from a GitHub secret to a temp file and deletes it.
* **Least privilege, two roles.** `THELOOK_LOADER` can only write tables in
  `THELOOK.RAW`. `THELOOK_TRANSFORMER` can read `RAW` and create its own
  schemas, but cannot change `RAW`. Both roll up to `SYSADMIN`.

## Steps

### 1. Generate the key pair (Mac Terminal)

```bash
mkdir -p ~/.snowflake/keys && chmod 700 ~/.snowflake/keys
cd ~/.snowflake/keys
openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 aes-256-cbc -inform PEM -out thelook_rsa_key.p8
```

It asks for a passphrase twice. Choose one and keep it in a password manager. Then:

```bash
openssl rsa -in thelook_rsa_key.p8 -pubout -out thelook_rsa_key.pub
chmod 600 thelook_rsa_key.p8
ls -l
```

It asks for the same passphrase once more.

`thelook_rsa_key.p8` is the **private** key (secret, stays here).
`thelook_rsa_key.pub` is the **public** key (safe to paste into Snowflake).

### 2. Create the Snowflake objects (Snowsight)

1. Sign in to Snowsight. The URL `app.snowflake.com/<org>/<account>/` gives
   the **account identifier** `ORG-ACCOUNT` (also under your name → **Account**
   → **View account details**). Run `select current_user();` in a worksheet
   for your exact **user name**: it can differ in case from the login name.
2. **Projects → Workspaces** (or **Worksheets**) → **+ SQL File / SQL Worksheet**.
3. Paste `setup.sql`, replace `YOUR_SNOWSIGHT_USERNAME` (2 places, inside the
   double quotes) with that exact user name, and **Run All** (Cmd+Shift+Enter). The last three `SHOW GRANTS` results list what
   each role and the service user received.
4. In Terminal, copy the public key as one line:
   ```bash
   grep -v "PUBLIC KEY" ~/.snowflake/keys/thelook_rsa_key.pub | tr -d '\n' | pbcopy
   ```
5. New worksheet → paste `register_key.sql`, replace `PASTE_PUBLIC_KEY_HERE`
   with the clipboard (Cmd+V), **Run All**. In the `DESC USER` result,
   `RSA_PUBLIC_KEY_FP` must equal `SHA256:` + the output of:
   ```bash
   openssl rsa -pubin -in ~/.snowflake/keys/thelook_rsa_key.pub -outform DER \
     | openssl dgst -sha256 -binary | openssl enc -base64
   ```

### 3. Configure and test the connection (Mac Terminal)

Add to `.env` in the repo (it is git-ignored):

```bash
SNOWFLAKE_ACCOUNT=ORGNAME-ACCOUNTNAME
SNOWFLAKE_USER=THELOOK_SVC
SNOWFLAKE_PRIVATE_KEY_PATH=/Users/<you>/.snowflake/keys/thelook_rsa_key.p8
SNOWFLAKE_PRIVATE_KEY_PASSPHRASE=<your passphrase>
SNOWFLAKE_ROLE=THELOOK_TRANSFORMER
SNOWFLAKE_LOADER_ROLE=THELOOK_LOADER
SNOWFLAKE_WAREHOUSE=THELOOK_WH
SNOWFLAKE_DATABASE=THELOOK
SNOWFLAKE_SCHEMA=DBT_DEV
```

```bash
make setup-sf
make sf-check
```

`setup-sf` installs dbt-snowflake and the loader libraries into `.venv`. `sf-check` should print two
`OK account=... user=THELOOK_SVC role=...` lines, then dbt debug's `All checks passed!`.

### 4. Load theLook into Snowflake (Mac Terminal)

```bash
make sf-load
```

1. Freezes the 7 public tables into `<GCP_PROJECT_ID>.thelook_raw` in
   BigQuery (`CREATE TABLE AS SELECT`, allowed in the sandbox).
2. Extracts each table with the BigQuery Python client to
   `data/snowflake_load/*.parquet` (git-ignored). No GCS bucket.
3. `CREATE OR REPLACE TABLE` in `THELOOK.RAW`, `PUT` the file to
   `@RAW.LOAD_STAGE`, `COPY INTO` the table.
4. Compares BigQuery snapshot vs Snowflake per table: row count, sum of the
   primary key, min/max `created_at` to the microsecond. Prints a table,
   writes `docs/snowflake_load.json`, exits non-zero on any mismatch.

### 5. Build on both warehouses and compare (Mac Terminal)

```bash
make build-sf
make build-bq-snapshot
make compare
```

`build-sf` runs `dbt build --target snowflake` (artifacts in `target/snowflake/`), `build-bq-snapshot` runs
`dbt build --target bigquery` on the same snapshot (`target/bigquery/`), and `compare` writes the side-by-side
table into `README.md`.

### 6. Optional: CI on Snowflake

GitHub → **Settings → Secrets and variables → Actions** → add
`SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER` (`THELOOK_SVC`),
`SNOWFLAKE_PRIVATE_KEY` (the full contents of `thelook_rsa_key.p8`,
including the BEGIN/END lines: `pbcopy < ~/.snowflake/keys/thelook_rsa_key.p8`)
and `SNOWFLAKE_PRIVATE_KEY_PASSPHRASE`. Pull requests then also build on
Snowflake. Delete the secrets when the trial ends and the job skips itself.

## Cost

* `THELOOK_WH` is **X-SMALL** (1 credit per hour while running, billed per
  second with a 60-second minimum each time it resumes) and **suspends after
  60 seconds idle**, so it only bills while dbt or the loader is running.
* `THELOOK_RM` **suspends the warehouse at 10 credits per month**, so a
  mistake cannot drain the trial's credits.
* No clustering keys on Snowflake (Automatic Clustering is a paid background
  service; these tables are too small to need it).
* Measured credits: run `usage.sql` a few hours after a build
  (`ACCOUNT_USAGE` lags by up to ~3 hours).
