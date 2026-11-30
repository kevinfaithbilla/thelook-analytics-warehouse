/*
  Product performance. One row per product that has ever been ordered.
  Return rate = returned units / units sold (cancelled units excluded).
*/

with items as (

    select * from {{ ref('fct_order_items') }}

),

products as (

    select * from {{ ref('dim_products') }}

),

by_product as (

    select
        product_key,
        {{ count_if('not is_cancelled') }} as units_sold,
        {{ count_if('is_returned and not is_cancelled') }} as units_returned,
        {{ count_if('is_cancelled') }} as units_cancelled,
        count(distinct case when not is_cancelled then order_id end) as order_count,
        sum(gross_sale_amount) as gross_revenue,
        sum(net_sale_amount) as net_revenue,
        sum(net_cost_amount) as net_cost,
        sum(net_margin_amount) as net_margin,
        min(order_date_key) as first_sold_date,
        max(order_date_key) as last_sold_date
    from items
    group by product_key

)

select
    products.product_key,
    products.product_id,
    products.product_name,
    products.brand,
    products.category,
    products.department,
    products.retail_price,
    by_product.units_sold,
    by_product.units_returned,
    by_product.units_cancelled,
    by_product.order_count,
    by_product.gross_revenue,
    by_product.net_revenue,
    by_product.net_cost,
    by_product.net_margin,
    round({{ dbt_utils.safe_divide('by_product.net_margin', 'by_product.net_revenue') }}, 4) as net_margin_pct,
    round({{ dbt_utils.safe_divide('by_product.units_returned', 'by_product.units_sold') }}, 4) as return_rate,
    by_product.first_sold_date,
    by_product.last_sold_date,
    rank() over (partition by products.category order by by_product.net_revenue desc) as revenue_rank_in_category
from by_product
inner join products
    on by_product.product_key = products.product_key
