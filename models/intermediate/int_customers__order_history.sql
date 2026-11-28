/*
  Per-customer purchase history across all valid (non-cancelled) orders.
  One row per customer who has placed at least one valid order.
*/

with valid_orders as (

    select *
    from {{ ref('int_orders__summarized') }}
    where is_valid_order

)

select
    customer_id,
    min(created_at) as first_order_at,
    max(created_at) as last_order_at,
    {{ month_start('cast(min(created_at) as date)') }} as cohort_month,
    count(*) as order_count,
    sum(item_count) as item_count,
    sum(net_revenue) as lifetime_net_revenue,
    sum(net_margin) as lifetime_net_margin,
    {{ count_if("order_status = 'Returned'") }} as returned_order_count
from valid_orders
group by customer_id
