-- Revenue, prices and totals can never be negative at any layer.
-- Returns offending rows; any row = failure.

select
    'fct_order_items' as model_name,
    cast(order_item_id as {{ dbt.type_string() }}) as record_id
from {{ ref('fct_order_items') }}
where sale_price < 0 or gross_sale_amount < 0 or net_sale_amount < 0

union all

select
    'fct_orders' as model_name,
    cast(order_id as {{ dbt.type_string() }}) as record_id
from {{ ref('fct_orders') }}
where order_total < 0 or gross_revenue < 0 or net_revenue < 0

union all

select
    'mart_product_performance' as model_name,
    cast(product_id as {{ dbt.type_string() }}) as record_id
from {{ ref('mart_product_performance') }}
where gross_revenue < 0 or net_revenue < 0
