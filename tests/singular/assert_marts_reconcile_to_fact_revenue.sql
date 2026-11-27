-- Business marts must add back up to the fact table: no revenue lost or
-- double-counted by joins or filters. Tolerance: 1 dollar overall.

with totals as (

    select
        (select sum(net_sale_amount) from {{ ref('fct_order_items') }}) as fact_net_revenue,
        (select sum(net_revenue) from {{ ref('fct_orders') }}) as orders_net_revenue,
        (select sum(net_revenue) from {{ ref('mart_product_performance') }}) as product_mart_net_revenue,
        (select sum(net_revenue) from {{ ref('mart_category_performance_monthly') }}) as category_mart_net_revenue,
        (select sum(lifetime_net_revenue) from {{ ref('mart_customer_lifetime_value') }}) as clv_mart_net_revenue

)

select *
from totals
where
    abs(fact_net_revenue - orders_net_revenue) > 1
    or abs(fact_net_revenue - product_mart_net_revenue) > 1
    or abs(fact_net_revenue - category_mart_net_revenue) > 1
    -- CLV covers valid (non-cancelled) orders only; cancelled orders carry 0 net revenue,
    -- so this must still match.
    or abs(fact_net_revenue - clv_mart_net_revenue) > 1
