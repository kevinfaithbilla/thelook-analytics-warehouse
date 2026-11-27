{% docs __overview__ %}
# theLook E-commerce Analytics Warehouse

A dbt + BigQuery warehouse over Google's **synthetic** theLook e-commerce
dataset (`bigquery-public-data.thelook_ecommerce`).

| Layer | Dataset suffix | Materialization | Role |
|---|---|---|---|
| Staging | `_staging` | view | One model per source table: rename, cast, clean |
| Intermediate | `_intermediate` | table | Reusable business logic (revenue rules, sessions, customer history) |
| Core | `_core` | table (incremental with billing) | Star schema: 3 facts, 4 dimensions |
| Analytics | `_analytics` | table | CLV, RFM, cohort retention, funnel, product & category performance |

**Revenue definitions used everywhere**

- *Gross* = sale price of items not cancelled
- *Net* = gross minus returned items
- *Net margin* = net revenue minus the actual cost of the inventory units kept

Open the lineage graph (button, bottom right) to follow any metric back to its source columns.
{% enddocs %}
