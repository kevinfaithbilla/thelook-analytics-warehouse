/*
  Order header + totals rolled up from its line items.
  One row per order.
*/

with orders as (

    select * from {{ ref('stg_thelook__orders') }}

),

item_totals as (

    select
        order_id,
        count(*) as item_count,
        sum(sale_price) as order_total,
        sum(gross_sale_amount) as gross_revenue,
        sum(net_sale_amount) as net_revenue,
        sum(net_cost_amount) as net_cost,
        sum(net_margin_amount) as net_margin,
        {{ count_if('is_returned') }} as returned_item_count,
        {{ count_if('is_cancelled') }} as cancelled_item_count
    from {{ ref('int_order_items__enriched') }}
    group by order_id

)

select
    orders.order_id,
    orders.customer_id,
    orders.order_status,
    orders.created_at,
    orders.shipped_at,
    orders.delivered_at,
    orders.returned_at,
    orders.item_count_reported,
    coalesce(item_totals.item_count, 0) as item_count,
    coalesce(item_totals.order_total, 0) as order_total,
    coalesce(item_totals.gross_revenue, 0) as gross_revenue,
    coalesce(item_totals.net_revenue, 0) as net_revenue,
    coalesce(item_totals.net_cost, 0) as net_cost,
    coalesce(item_totals.net_margin, 0) as net_margin,
    coalesce(item_totals.returned_item_count, 0) as returned_item_count,
    coalesce(item_totals.cancelled_item_count, 0) as cancelled_item_count,
    orders.order_status != 'Cancelled' as is_valid_order
from orders
left join item_totals
    on orders.order_id = item_totals.order_id
