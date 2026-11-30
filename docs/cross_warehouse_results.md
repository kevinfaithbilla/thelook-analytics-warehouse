# BigQuery vs Snowflake: measured results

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
