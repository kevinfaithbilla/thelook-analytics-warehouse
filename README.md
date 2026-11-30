# E-commerce Analytics Warehouse — dbt on BigQuery and Snowflake

![PR checks](https://github.com/kevinfaithbilla/thelook-analytics-warehouse/actions/workflows/pr.yml/badge.svg)
![Daily build](https://github.com/kevinfaithbilla/thelook-analytics-warehouse/actions/workflows/daily.yml/badge.svg)

A production-style analytics engineering project: raw e-commerce data in BigQuery is modeled with **dbt** into a tested **star schema** and business marts (customer lifetime value, RFM segmentation, cohort retention, conversion funnel, product and category performance). It is linted and tested on every pull request, rebuilt daily by **GitHub Actions**, documented on **GitHub Pages**, and visualized in **Looker Studio**. The whole thing runs on the free **BigQuery sandbox**.

The **same dbt models also build on Snowflake**: one codebase, two warehouses, with every SQL dialect difference handled by cross-database macros and both builds compared value by value ([Runs on BigQuery and Snowflake](#runs-on-bigquery-and-snowflake)).

**Links:** [dbt docs & lineage](https://kevinfaithbilla.github.io/thelook-analytics-warehouse/) · [Looker Studio dashboard](#dashboard) · [Measured results](#results) · [BigQuery vs Snowflake](#runs-on-bigquery-and-snowflake)

> **About the data.** [theLook eCommerce](https://console.cloud.google.com/marketplace/product/bigquery-public-data/thelook-ecommerce) (`bigquery-public-data.thelook_ecommerce`) is a **synthetic** dataset published by Google: a fictional online clothing store whose customers, orders, products and web events are generated, not real. Google keeps adding new rows, so counts change from day to day. Numbers in this repo describe the pipeline's behavior on that data, not a real business.

---

## Architecture

```mermaid
flowchart LR
    subgraph SRC["bigquery-public-data.thelook_ecommerce (synthetic)"]
        O[(orders)]; OI[(order_items)]; P[(products)]; U[(users)]
        E[(events)]; II[(inventory_items)]; DC[(distribution_centers)]
    end
    subgraph STG["staging (views)"]
        S["7 stg_thelook__* models<br/>rename · cast · clean"]
    end
    subgraph INT["intermediate (tables)"]
        I1[int_order_items__enriched]
        I2[int_orders__summarized]
        I3[int_customers__order_history]
        I4[int_web_sessions]
    end
    subgraph CORE["core: star schema"]
        F1[fct_orders]; F2[fct_order_items]; F3[fct_web_events]
        D1[dim_customers]; D2[dim_products]; D3[dim_date]; D4[dim_distribution_centers]
    end
    subgraph MART["analytics: business marts"]
        M1[mart_customer_lifetime_value]
        M2[mart_customer_rfm]
        M3[mart_cohort_retention]
        M4[mart_conversion_funnel]
        M5[mart_product_performance]
        M6[mart_category_performance_monthly]
    end
    SRC --> STG --> INT --> CORE --> MART --> LS[Looker Studio]
    GH[GitHub Actions] -. "PR: sqlfluff + dbt build<br/>daily: dbt build + docs" .-> CORE
    GH -. publishes .-> PG[dbt docs on GitHub Pages]
```

| Layer | BigQuery dataset | Materialization | Purpose |
|---|---|---|---|
| Sources | `bigquery-public-data.thelook_ecommerce` | — | 7 raw tables, read only, with freshness checks |
| Staging | `<target>_staging` | view | One model per source table: rename, cast, trim, drop unused/PII columns |
| Intermediate | `<target>_intermediate` | table | Shared logic: revenue rules, order totals, customer history, sessionization |
| Core | `<target>_core` | table (incremental when billing is on) | Kimball star schema |
| Analytics | `<target>_analytics` | table | Business marts for the dashboard |

`<target>` is `thelook` in production, `dbt_dev` locally, and `dbt_pr_<n>` for pull requests.

## Data model

```mermaid
erDiagram
    dim_customers ||--o{ fct_orders : places
    dim_customers ||--o{ fct_order_items : buys
    dim_customers |o--o{ fct_web_events : "browses (null = anonymous)"
    dim_products ||--o{ fct_order_items : "is sold as"
    dim_distribution_centers ||--o{ fct_order_items : ships
    dim_distribution_centers ||--o{ dim_products : stocks
    dim_date ||--o{ fct_orders : order_date_key
    dim_date ||--o{ fct_order_items : order_date_key
    dim_date ||--o{ fct_web_events : event_date_key
    fct_orders ||--|{ fct_order_items : contains

    fct_orders {
        int64 order_id PK
        string customer_key FK
        date order_date_key FK
        string order_status
        int64 item_count
        numeric order_total
        numeric net_revenue
        numeric net_margin
        float64 hours_to_ship
    }
    fct_order_items {
        int64 order_item_id PK
        int64 order_id FK
        string customer_key FK
        string product_key FK
        string distribution_center_key FK
        date order_date_key FK
        numeric sale_price
        numeric unit_cost
        numeric net_sale_amount
        numeric net_margin_amount
        bool is_returned
        bool is_cancelled
    }
    fct_web_events {
        int64 event_id PK
        string session_id
        string customer_key FK
        date event_date_key FK
        string event_type
        string traffic_source
        string browser
    }
    dim_customers {
        string customer_key PK
        int64 customer_id
        string age_band
        string country
        string acquisition_channel
        date first_order_date
        date cohort_month
    }
    dim_products {
        string product_key PK
        int64 product_id
        string category
        string department
        string brand
        numeric retail_price
    }
    dim_date { date date_key PK }
    dim_distribution_centers { string distribution_center_key PK }
```

**Fact grains:** `fct_orders` = one row per order · `fct_order_items` = one row per item sold · `fct_web_events` = one row per clickstream event.

## Business marts

| Mart | Grain | What it answers |
|---|---|---|
| `mart_customer_lifetime_value` | customer | Lifetime net revenue and margin, AOV, tenure, CLV quartile |
| `mart_customer_rfm` | customer | Recency / frequency / monetary scores and 8 named segments (Champions, At Risk, Lost, …) |
| `mart_cohort_retention` | cohort month × months since first order | Share of each monthly cohort that orders again in month 1, 2, 3, … (dense grid) |
| `mart_conversion_funnel` | month × traffic source × browser | Sessions → product view → cart → purchase, step and overall conversion |
| `mart_product_performance` | product | Units, net revenue, margin %, return rate, rank in category |
| `mart_category_performance_monthly` | month × department × category | Trend of revenue, margin and return rate |

**Revenue definitions** (one place, `int_order_items__enriched`, used everywhere):
*gross* = items not cancelled · *net* = gross minus returned items · *net margin* = net revenue minus the actual cost of the inventory units kept.

## Design decisions

**Why a star schema.** Facts at a clear grain surrounded by conformed dimensions make every dashboard question a simple join plus group-by, keep definitions in one place (a customer means the same thing in the orders fact and the web-events fact), and are what BI tools such as Looker Studio handle best. Business marts are built *on top of* the star, so they inherit its tested definitions instead of re-deriving them from raw data.

**Why staging → intermediate → marts.** Staging is a thin, one-to-one cleanup of each source, so source quirks are fixed once. Intermediate models hold logic that several marts need (revenue rules, sessionization, customer history) and are materialized as tables, so each public table is scanned once per run rather than once per downstream model.

**Why these tests.** Each test guards a specific way an analytics model breaks silently:

| Test | Guards against |
|---|---|
| `unique` + `not_null` on every primary key | Duplicated rows inflating revenue; broken grain |
| `relationships` from every fact to every dimension | Orphan keys that disappear from joined reports |
| `accepted_values` on statuses, event types, segments | New upstream values that would fall out of filters unnoticed |
| `dbt_utils.accepted_range` on rates and amounts | Rates above 100%, negative counts |
| `assert_order_totals_reconcile_with_items` | Order totals drifting from the items they are made of |
| `assert_marts_reconcile_to_fact_revenue` | Joins in the marts dropping or double-counting revenue |
| `assert_no_negative_revenue` | Sign errors in return / cancellation logic |
| `assert_order_item_count_matches_header` | Source header and line items disagreeing |
| `assert_cohort_month_zero_is_full_retention` | Broken cohort assignment |
| `assert_funnel_steps_never_increase` | A funnel that widens, which is logically impossible |
| `assert_every_purchaser_is_segmented` | Customers lost between dim_customers and the CLV/RFM marts |
| `assert_fulfilment_timestamps_in_order` | Ship-before-order or deliver-before-ship timestamps |
| 2 **unit tests** (dbt 1.8+) | Revenue rules and RFM scoring checked on hand-written inputs, independent of the live data |

The project defines **125 data tests** (117 generic, including 12 on the sources, plus 8 singular) and **2 unit tests**. `dbt build` runs each test right after its model and skips everything downstream of a failure.

**Smaller choices worth knowing about**

- **Money is an exact decimal** (`NUMERIC` on BigQuery, `NUMBER(38,2)` on Snowflake), rounded to cents in staging, so sums are exact.
- **Surrogate keys** are MD5 hashes (`dbt_utils.generate_surrogate_key`), so facts and dimensions can be rebuilt independently and still join.
- **Reproducible "today"**: recency and tenure are measured against the latest order date in the data (`as_of_date` var), not `current_date()`.
- **RFM frequency uses fixed bands** (1, 2, 3, 4, 5+ orders) instead of quintiles: most customers have one or two orders, and quintiles would give identical customers different scores.
- **The funnel uses "furthest step reached"**, so a purchase session also counts as a cart and product-view session even if an event is missing from the log.
- **Personal data stays out**: names, emails, street addresses and IP addresses are never selected, even though theLook's people are synthetic.

## Running on the BigQuery sandbox

The sandbox needs no credit card, but it has rules that shaped the design:

| Sandbox rule | What this project does |
|---|---|
| **No DML** (`INSERT`, `UPDATE`, `MERGE`) | Everything is a `view` or `table` (`CREATE OR REPLACE`). The two large facts *can* be incremental: `--vars '{use_incremental: true}'` switches them to `merge` on their keys with a lookback window. That only works with billing enabled; it is compile-checked but cannot run on the sandbox. |
| **Tables, views and partitions expire after 60 days** | The daily build recreates everything, so nothing reaches the 60-day limit. |
| **Partition expiration counts from each partition's date** | Partitioning 2019+ order history would make BigQuery delete every partition older than ~60 days. Facts are therefore **clustered** (always on) and **partitioned only behind `enable_partitioning`**, for billing-enabled projects. |
| **1 TB of query processing per month** | Only needed columns are selected; intermediate tables avoid repeated source scans; every query has a 10 GB `maximum_bytes_billed` cap; the dashboard reads small mart tables. The measured cost of a full build is in [Results](#results). |
| **10 GB storage** | Measured storage of all models is in [Results](#results). |

To enable the billing-only features after attaching a billing account:

```bash
dbt build --profiles-dir profiles --vars '{use_incremental: true, enable_partitioning: true}' --full-refresh   # first time
dbt build --profiles-dir profiles --vars '{use_incremental: true, enable_partitioning: true}'                  # afterwards
```

## Setup

**Prerequisites:** Python 3.10+, the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install) (`gcloud`), a Google account.

1. **Create a sandbox project.** Open <https://console.cloud.google.com/bigquery>, accept the terms, and note the project ID. No billing account is needed.
2. **Configure and install:**
   ```bash
   git clone https://github.com/kevinfaithbilla/thelook-analytics-warehouse.git
   cd thelook-analytics-warehouse
   cp .env.example .env          # then set GCP_PROJECT_ID in .env
   make setup                    # .venv + dbt + sqlfluff + dbt packages
   make auth                     # browser login: gcloud application-default credentials
   make debug                    # "All checks passed!"
   ```
3. **Build, test and record results:**
   ```bash
   make all      # lint -> dbt build (models + all tests) -> results -> docs
   make docs-serve   # browse the docs and lineage graph locally
   ```

`make help` lists every command.

### GitHub Actions

1. In Google Cloud: **IAM & Admin → Service Accounts → Create** `dbt-ci`, with roles **BigQuery Job User** and **BigQuery Data Editor**. Then **Keys → Add key → JSON**.
2. In GitHub: **Settings → Secrets and variables → Actions**, add `GCP_PROJECT_ID` and `GCP_SA_KEY` (paste the whole JSON file). Delete the downloaded key file afterwards.
3. **Settings → Pages → Source: GitHub Actions.**

| Workflow | Trigger | Steps |
|---|---|---|
| `pr.yml` | Pull request to `main` | sqlfluff lint (dbt templater) → `dbt build` into `dbt_pr_<n>_*` → results in the job summary → drop the PR datasets. Optional Snowflake job when `SNOWFLAKE_*` secrets exist |
| `daily.yml` | Daily 10:23 UTC, push to `main`, manual | source freshness (warn) → `dbt build` into `thelook_*` → results in the job summary → docs to GitHub Pages |

**Secrets hygiene:** `profiles/profiles.yml` is committed because it contains only `env_var()` lookups. Key files, `.env`, and any root `profiles.yml` are git-ignored. CI writes the key to a temporary file through `google-github-actions/auth`.

## Dashboard

Built in Looker Studio on the `thelook_analytics` and `thelook_core` datasets. **[Open the live report](https://datastudio.google.com/reporting/d96a2696-2add-4b85-b187-c838c3478ffb)**

| Page | Charts | Source |
|---|---|---|
| Executive overview | Net revenue, orders, AOV scorecards; monthly revenue trend; revenue by department | `fct_orders`, `mart_category_performance_monthly` |
| Customers | RFM segment sizes and revenue; CLV tier by acquisition channel; cohort retention heatmap | `mart_customer_rfm`, `mart_customer_lifetime_value`, `mart_cohort_retention` |
| Funnel | Sessions → product → cart → purchase by traffic source; conversion trend | `mart_conversion_funnel` |
| Products | Top products by net revenue; return rate by category; margin % vs. units | `mart_product_performance`, `mart_category_performance_monthly` |

Screenshots:

| | |
|---|---|
| ![Executive overview](docs/images/dashboard_overview.png) | ![Customers](docs/images/dashboard_customers.png) |
| ![Funnel](docs/images/dashboard_funnel.png) | ![dbt lineage graph](docs/images/dbt_lineage.png) |

## Results

Every number below is generated by `scripts/collect_results.py` from the artifacts of a real run (`target/run_results.json`) and BigQuery table metadata. Nothing here is typed in by hand.

<!-- RESULTS:START -->
_Measured from a real `dbt build` run on 2026-11-27 20:06:13 UTC (dbt 1.12.7, target `dev`). Regenerate with `make results`._

| Metric | Value |
|---|---|
| Wall-clock build time | 46.9 s |
| Models built | 24 of 24 |
| Data tests passed | 125 of 125 (warn: 0, fail: 0, error: 0) |
| Unit tests passed | 2 of 2 |
| Bytes processed (all queries) | 1.2 GB |
| Bytes billed (all queries) | 2.3 GB |
| Share of 1 TB monthly free tier, per build | 0.223% |

**Slowest steps**

| Node | Seconds |
|---|---|
| `int_web_sessions` | 9.5 |
| `mart_customer_lifetime_value` | 4.7 |
| `int_order_items__enriched` | 4.7 |
| `fct_web_events` | 4.5 |
| `test_int_order_items_revenue_rules` | 4.4 |

**Row counts and storage (BigQuery table metadata)**

| Model | Type | Rows | Size |
|---|---|---:|---:|
| `stg_thelook__distribution_centers` | view | – | – |
| `stg_thelook__events` | view | – | – |
| `stg_thelook__inventory_items` | view | – | – |
| `stg_thelook__order_items` | view | – | – |
| `stg_thelook__orders` | view | – | – |
| `stg_thelook__products` | view | – | – |
| `stg_thelook__users` | view | – | – |
| `int_customers__order_history` | table | 71,999 | 6.0 MB |
| `int_order_items__enriched` | table | 181,856 | 31.4 MB |
| `int_orders__summarized` | table | 125,165 | 18.6 MB |
| `int_web_sessions` | table | 681,856 | 77.7 MB |
| `dim_customers` | table | 100,000 | 15.2 MB |
| `dim_date` | table | 4,748 | 423.3 KB |
| `dim_distribution_centers` | table | 10 | 749 B |
| `dim_products` | table | 29,120 | 6.9 MB |
| `fct_order_items` | table | 181,856 | 46.3 MB |
| `fct_orders` | table | 125,165 | 23.9 MB |
| `fct_web_events` | table | 2,431,361 | 365.8 MB |
| `mart_category_performance_monthly` | table | 3,310 | 477.5 KB |
| `mart_cohort_retention` | table | 4,560 | 253.8 KB |
| `mart_conversion_funnel` | table | 2,375 | 222.7 KB |
| `mart_customer_lifetime_value` | table | 71,999 | 15.5 MB |
| `mart_customer_rfm` | table | 71,999 | 8.6 MB |
| `mart_product_performance` | table | 29,053 | 7.8 MB |
| **Total stored** | | | **625.0 MB** |
<!-- RESULTS:END -->

## Runs on BigQuery and Snowflake

The project has one set of models and two targets. `dbt build --target bigquery` and `dbt build --target snowflake` run the same 24 models and 127 tests. Nothing is forked: every place the two SQL dialects differ goes through a macro in [`macros/cross_db.sql`](macros/cross_db.sql) (dispatched with `adapter.dispatch`) or a dbt / dbt_utils cross-database macro.

```mermaid
flowchart LR
    PUB[(bigquery-public-data<br/>thelook_ecommerce)] -- "CREATE TABLE AS SELECT<br/>(frozen snapshot)" --> SNAP[(your project<br/>thelook_raw)]
    SNAP -- "BigQuery Python client<br/>→ Parquet" --> PQ[/data/snowflake_load/*.parquet/]
    PQ -- "PUT → @RAW.LOAD_STAGE<br/>COPY INTO" --> RAW[(Snowflake<br/>THELOOK.RAW)]
    SNAP --> DBTB["dbt build --target bigquery<br/>--vars thelook_source: snapshot"]
    RAW --> DBTS["dbt build --target snowflake"]
    DBTB --> CMP{{scripts/compare_targets.py<br/>same checks on both}}
    DBTS --> CMP
```

**Why a snapshot.** theLook keeps growing, so a copy loaded into Snowflake would never match the live public tables. `scripts/snowflake/load_raw.py` freezes the tables into the BigQuery project first, then loads that same snapshot into Snowflake. With `--vars '{thelook_source: snapshot}'` BigQuery builds from the snapshot too. Both warehouses read identical rows, so any difference in the outputs is a dialect bug, not data drift. CI and the daily production build still read the live public data (the default, `thelook_source: public`).

**How sources switch.** `_thelook__sources.yml` picks the database and schema from `target.type`: `bigquery-public-data.thelook_ecommerce` (or the snapshot) on BigQuery, `THELOOK.RAW` on Snowflake. The staging models do not change.

### Measured results

<!-- XWH:START -->
_Measured from real `dbt build` runs: BigQuery on 2026-11-30 07:07:02 UTC, Snowflake on 2026-11-30 07:01:15 UTC (dbt 1.12.7), both reading the same frozen snapshot of theLook. Regenerate with `make compare`._

| | BigQuery (sandbox, on-demand) | Snowflake (X-SMALL warehouse) |
|---|---|---|
| dbt build wall-clock time | 41.8 s | 17.8 s |
| Models built | 24 of 24 | 24 of 24 |
| Data tests passed | 125 of 125 | 125 of 125 |
| Unit tests passed | 2 of 2 | 2 of 2 |
| Data processed by the build | 2.3 GB billed | 2.9 GB scanned |
| Warehouse queries (Snowflake) | – | 177 queries, 28.0 s total execution |

**Source load: BigQuery snapshot → Snowflake RAW** (verified 2026-11-30 06:49 UTC by `scripts/snowflake/load_raw.py`: row count, sum of primary keys, min/max `created_at`)

| Table | BigQuery snapshot rows | Snowflake RAW rows | Key sum | created_at min/max | Match |
|---|---:|---:|:---:|:---:|:---:|
| `orders` | 125,317 | 125,317 | same | same | yes |
| `order_items` | 181,439 | 181,439 | same | same | yes |
| `products` | 29,120 | 29,120 | same | n/a | yes |
| `users` | 100,000 | 100,000 | same | same | yes |
| `events` | 2,424,279 | 2,424,279 | same | same | yes |
| `inventory_items` | 489,926 | 489,926 | same | same | yes |
| `distribution_centers` | 10 | 10 | same | n/a | yes |

**Same models, same data: key mart values on both warehouses**

| Model | Check | BigQuery | Snowflake | Match |
|---|---|---:|---:|:---:|
| `fct_orders` | orders | 125,317 | 125,317 | yes |
| `fct_orders` | net revenue ($) | 8,104,295.33 | 8,104,295.33 | yes |
| `fct_orders` | sum of hours_to_ship | 2,942,741.82 | 2,942,741.82 | yes |
| `fct_order_items` | order lines | 181,439 | 181,439 | yes |
| `fct_order_items` | net margin ($) | 4,199,127.28 | 4,199,127.28 | yes |
| `fct_web_events` | web events | 2,424,279 | 2,424,279 | yes |
| `int_web_sessions` | sessions | 681,439 | 681,439 | yes |
| `int_web_sessions` | sum of session_duration_seconds | 16,888,895,182 | 16,888,895,182 | yes |
| `int_web_sessions` | sessions whose first source is Email | 306,785 | 306,785 | yes |
| `dim_customers` | customers | 100,000 | 100,000 | yes |
| `dim_date` | days | 4,748 | 4,748 | yes |
| `dim_date` | weekend days | 1,356 | 1,356 | yes |
| `dim_date` | sum of iso_week | 126,142 | 126,142 | yes |
| `dim_date` | Mondays named 'Monday' | 679 | 679 | yes |
| `mart_customer_lifetime_value` | purchasing customers | 72,005 | 72,005 | yes |
| `mart_customer_lifetime_value` | lifetime net margin ($) | 4,199,127.28 | 4,199,127.28 | yes |
| `mart_customer_rfm` | Champions | 1,627 | 1,627 | yes |
| `mart_cohort_retention` | cohort-month rows | 4,560 | 4,560 | yes |
| `mart_cohort_retention` | sum of active_customers | 103,295 | 103,295 | yes |
| `mart_conversion_funnel` | funnel rows | 2,375 | 2,375 | yes |
| `mart_conversion_funnel` | purchase sessions | 181,439 | 181,439 | yes |
| `mart_product_performance` | products sold | 29,043 | 29,043 | yes |
| `mart_product_performance` | units sold | 154,211 | 154,211 | yes |
| `mart_category_performance_monthly` | category-month rows | 3,333 | 3,333 | yes |

24 of 24 checks identical.
<!-- XWH:END -->

_Reading the table: one real run per warehouse, not a benchmark. BigQuery on-demand bills bytes scanned, with a 10 MB minimum per query, so 152 small queries add up. Snowflake bills warehouse seconds (X-SMALL = 1 credit/hour, 60 s minimum per resume), so bytes scanned do not drive its cost. Measured credits come from [`usage.sql`](scripts/snowflake/usage.sql) after ACCOUNT_USAGE catches up (≈3 h)._

### Dialect differences and how I solved them

**How they were found.** All of these except #19 were found *before* touching Snowflake. I read every model for BigQuery-only syntax and read dbt-bigquery's own macro source. I compiled the whole project offline for both adapters, and diffed the compiled BigQuery SQL against `main` to prove BigQuery output was unchanged. #13 only showed up in that compiled-SQL diff, and #14 only when the offline compile tried to query the warehouse. As a result, the **first `dbt build --target snowflake` passed on its first run (151 of 151)**. #19 was hit for real while running the setup script. The impact of #1 and #2 on this data was then measured with [`scripts/snowflake/dialect_checks.sql`](scripts/snowflake/dialect_checks.sql).

| # | Difference | BigQuery | Snowflake | Fix | If ignored |
|---|---|---|---|---|---|
| 1 | Exact decimal for money | `NUMERIC` has 9 decimal places | `NUMERIC` without precision is `NUMBER(38,0)`, an integer | `money_type()`: `numeric` / `number(38,2)` | **Silent, measured**: 112,711 of 181,439 order lines change; total sales $10,793,389 instead of $10,785,844.51 (+$7,544.49) |
| 2 | Elapsed time | `TIMESTAMP_DIFF` counts whole units elapsed | `DATEDIFF` counts unit *boundaries* crossed (10:00:59 → 10:01:00 = 1 minute) | `timestamp_elapsed()`: microsecond difference, truncated | **Silent in general; measured 0 rows on theLook** (0 of 81,413 orders, 0 of 1,742,840 event gaps): theLook's generator spaces timestamps by whole minutes. Kept the macro so correctness does not depend on a data quirk |
| 3 | Day of week | `EXTRACT(DAYOFWEEK)`: 1 = Sunday | `DAYOFWEEK` depends on the `WEEK_START` parameter | `day_of_week()` from `DAYOFWEEKISO`, which ignores settings | **Silent**: wrong weekend flag |
| 4 | Month and day names | `FORMAT_DATE('%B')`, `'%A'`: "January", "Monday" | `MONTHNAME`/`DAYNAME` return "Jan"/"Mon"; no full-day-name format | `month_name()` = `TO_CHAR(d,'MMMM')`; `day_name()` maps the ISO day number | **Silent**: dimension labels change |
| 5 | Week start | `DATE_TRUNC(d, ISOWEEK)` | `DATE_TRUNC('week')` depends on `WEEK_START` | `iso_week_start()`; `iso_week()` = `WEEKISO` | **Silent** |
| 6 | First value in a group | `ARRAY_AGG(x IGNORE NULLS ORDER BY s LIMIT 1)[SAFE_OFFSET(0)]` | No `LIMIT` in `ARRAY_AGG`; nulls are dropped automatically; ordering via `WITHIN GROUP`; element is `VARIANT` | `first_non_null_string()` | Error |
| 7 | Conditional count | `COUNTIF` | `COUNT_IF` | `count_if()` | Error |
| 8 | Boolean aggregate | `LOGICAL_OR` | `BOOLOR_AGG` | `dbt.bool_or` | Error |
| 9 | Integer type name | `INT64` | `INT64` is not a type (`INTEGER` / `NUMBER(38,0)`) | `dbt.type_int()`; `dbt.type_string()` for `STRING` | Error |
| 10 | Date truncation | `DATE_TRUNC(d, MONTH)` (date first) | `DATE_TRUNC('month', d)` (part first) | `month_start()` wrapping `dbt.date_trunc` | Error |
| 11 | dbt's own cross-db macros change types on BigQuery | `dbt.date_trunc` returns `TIMESTAMP`, `dbt.dateadd` returns `DATETIME` (I read dbt-bigquery's macro source) | – | `month_start()` / `add_months()` cast back to `DATE` | **Silent on BigQuery**: column types change under the dashboard |
| 12 | Generating rows | `UNNEST(GENERATE_ARRAY / GENERATE_DATE_ARRAY)` | Not available (`GENERATOR` / `FLATTEN` instead) | `dbt_utils.generate_series`, with the day count computed in Jinja | Error |
| 13 | `generate_series` builds numbers with `POWER()` | `POWER` returns `FLOAT64`; `INTERVAL` then rejects it | `POWER` returns `FLOAT` | Cast `generated_number` to integer | Error on BigQuery (found by compiling and diffing the SQL) |
| 14 | `dbt_utils.date_spine` | Runs a query at *compile* time | Same | Replaced by `generate_series` + Jinja date math; compiles with no warehouse access | Slower compiles, no offline compile |
| 15 | Safe division, `IF()`, `CAST(... AS STRING)` | `SAFE_DIVIDE`, `IF`, `STRING` | Not available / `VARCHAR` | `dbt_utils.safe_divide`, `CASE WHEN`, `dbt.type_string()` | Error |
| 16 | "Now" and timestamp types | `TIMESTAMP` is a UTC instant; `CURRENT_TIMESTAMP()` matches it | `CURRENT_TIMESTAMP()` is `TIMESTAMP_LTZ` (session time zone); `dbt.current_timestamp()` is `TIMESTAMP_TZ` | Raw timestamps loaded as `TIMESTAMP_NTZ` holding UTC; `utc_now()` = `SYSDATE()` (UTC, NTZ) | **Silent**: `CAST(ts AS DATE)` can land on another day |
| 17 | Interval arithmetic | `TIMESTAMP_SUB(ts, INTERVAL n DAY)` | `DATEADD(day, -n, ts)` | `subtract_days()` (incremental lookback) | Error |
| 18 | Clustering | Free, cuts bytes scanned | A clustering key turns on Automatic Clustering, billed in credits | `cluster_keys()` returns no keys on Snowflake | **Cost** |
| 19 | Identifiers | Case-sensitive dataset names, lower case | Unquoted names fold to UPPER case; a quoted name keeps its case. My own trial user was created as `"kevinbillaunited"`, so `GRANT ... TO USER kevinbillaunited` failed with *does not exist* | Unquoted lower-case names in models; the setup script quotes the exact `current_user()` value | Error (hit during setup) |
| 20 | Sandbox limits | No DML, so no `MERGE`; incremental models cannot run | DML allowed | Same `use_incremental` switch; on Snowflake it can actually run | – |

### Setup and cost

The step-by-step guide is in [`scripts/snowflake/README.md`](scripts/snowflake/README.md). In short:

1. **Key pair:** generate an encrypted RSA key with `openssl` into `~/.snowflake/keys/`. The private key never enters the repo; only its path goes in `.env`.
2. **Snowsight worksheet:** run [`setup.sql`](scripts/snowflake/setup.sql) (warehouse, database, `RAW`, stage, roles, service user, resource monitor), then [`register_key.sql`](scripts/snowflake/register_key.sql) to attach the public key to `THELOOK_SVC`.
3. **Terminal:**
   ```bash
   make setup-sf
   make sf-check
   make sf-load
   make build-sf
   make build-bq-snapshot
   make compare
   ```
   In order: install dbt-snowflake and the loader libraries; test the key-pair login and `dbt debug`; load the
   BigQuery snapshot into `RAW` (Parquet → `PUT` / `COPY INTO`, verified); build on Snowflake; build on BigQuery
   from the same snapshot; write the results table above.

**Security.** dbt signs in as `THELOOK_SVC`, a `TYPE = SERVICE` user: no password, key-pair (JWT) only. There are two least-privilege roles. `THELOOK_LOADER` can only write `RAW`. `THELOOK_TRANSFORMER` reads `RAW` and owns the dbt schemas. Both roll up to `SYSADMIN`.

**Cost controls.**
- The warehouse is **X-SMALL**: 1 credit per hour while running, billed per second with a 60 s minimum per resume.
- It has **`AUTO_SUSPEND = 60`** and `AUTO_RESUME = TRUE`, so it only bills while a build or load is running.
- A **resource monitor** suspends it at **10 credits per month**.
- There are **no clustering keys** on Snowflake.
- Each statement has a 15-minute timeout.

Actual credits come from [`usage.sql`](scripts/snowflake/usage.sql) (`ACCOUNT_USAGE`).

**CI.** `pr.yml` has an optional `build (Snowflake, optional)` job. It builds into `DBT_PR_<n>_*` schemas and drops them afterwards, but only when the `SNOWFLAKE_*` repository secrets exist. Without them, for example after the trial ends, the job passes without doing anything, so CI never breaks. BigQuery remains the main CI and production target.

### Screenshots

| Snowsight: measuring two dialect traps on the loaded data | `dbt build --target snowflake` |
|---|---|
| ![Snowsight query](docs/images/snowflake_query.png) | ![dbt build on Snowflake](docs/images/snowflake_dbt_build.png) |

## Project layout

```
├── models/
│   ├── staging/thelook/      7 staging views + sources (freshness) + tests
│   ├── intermediate/         revenue rules, order totals, customer history, sessions (+ unit test)
│   └── marts/
│       ├── core/             fct_orders, fct_order_items, fct_web_events, 4 dimensions
│       ├── customers/        CLV, RFM (+ unit test), cohort retention
│       ├── marketing/        conversion funnel
│       └── product/          product & category performance, dashboard exposure
├── macros/                   cross_db.sql (BigQuery/Snowflake dialect macros), money, as-of date, RFM
├── tests/singular/           8 business-rule tests
├── analyses/                 source profiling query
├── scripts/
│   ├── collect_results.py    measured results -> docs/results.md + README
│   ├── compare_targets.py    BigQuery vs Snowflake side by side -> README
│   └── snowflake/            setup.sql, register_key.sql, load_raw.py, usage.sql, teardown.sql
├── profiles/profiles.yml     env-var-only profiles (bigquery/dev, snowflake, ci, prod)
├── .github/workflows/        pr.yml, daily.yml
├── docs/images/              dashboard and lineage screenshots
├── requirements-snowflake.txt  dbt-snowflake + loader libraries
├── .sqlfluff                 SQL style rules (dbt templater, BigQuery dialect)
└── Makefile                  one-command setup and build
```

## Next steps

- Add the real, obfuscated GA4 Google Merchandise Store export (`bigquery-public-data.ga4_obfuscated_sample_ecommerce`) as a second web-analytics source and compare its funnel with theLook's synthetic one.
- Snapshot order status changes (SCD type 2) once billing allows `MERGE`.
- Replace the JSON key with Workload Identity Federation (keyless GitHub → Google Cloud auth).

**Stack:** BigQuery · Snowflake · dbt Core 1.12 · dbt_utils · sqlfluff · GitHub Actions · GitHub Pages · Looker Studio · SQL · Python
