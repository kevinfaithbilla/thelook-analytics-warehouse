-- Every order's totals must equal the sum of its line items (to the cent),
-- and every order must have at least one item.

with item_totals as (

    select
        order_id,
        count(*) as item_count,
        sum(sale_price) as order_total,
        sum(net_sale_amount) as net_revenue
    from {{ ref('fct_order_items') }}
    group by order_id

)

select
    orders.order_id,
    orders.item_count,
    item_totals.item_count as items_in_fact,
    orders.order_total,
    item_totals.order_total as total_in_fact,
    orders.net_revenue,
    item_totals.net_revenue as net_in_fact
from {{ ref('fct_orders') }} as orders
left join item_totals
    on orders.order_id = item_totals.order_id
where
    item_totals.order_id is null
    or orders.item_count != item_totals.item_count
    or abs(orders.order_total - item_totals.order_total) > 0.01
    or abs(orders.net_revenue - item_totals.net_revenue) > 0.01
