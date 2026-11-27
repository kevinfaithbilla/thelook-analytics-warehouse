# Measured results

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
