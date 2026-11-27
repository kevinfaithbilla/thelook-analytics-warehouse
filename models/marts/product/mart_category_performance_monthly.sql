/*
  Category performance by month. Grain: month x department x category.
*/

with items as (

    select
        date_trunc(order_date_key, month) as order_month,
        product_key,
        order_id,
        is_cancelled,
        is_returned,
        gross_sale_amount,
        net_sale_amount,
        net_cost_amount,
        net_margin_amount
    from {{ ref('fct_order_items') }}

),

products as (

    select
        product_key,
        department,
        category
    from {{ ref('dim_products') }}

),

monthly as (

    select
        items.order_month,
        products.department,
        products.category,
        countif(not items.is_cancelled) as units_sold,
        countif(items.is_returned and not items.is_cancelled) as units_returned,
        count(distinct if(not items.is_cancelled, items.order_id, null)) as order_count,
        sum(items.gross_sale_amount) as gross_revenue,
        sum(items.net_sale_amount) as net_revenue,
        sum(items.net_cost_amount) as net_cost,
        sum(items.net_margin_amount) as net_margin
    from items
    inner join products
        on items.product_key = products.product_key
    group by items.order_month, products.department, products.category

)

select
    *,
    format_date('%Y-%m', order_month) as year_month,
    round(safe_divide(net_margin, net_revenue), 4) as net_margin_pct,
    round(safe_divide(units_returned, units_sold), 4) as return_rate
from monthly
