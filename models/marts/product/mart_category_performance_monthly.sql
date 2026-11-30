/*
  Category performance by month. Grain: month x department x category.
*/

with items as (

    select
        {{ month_start('order_date_key') }} as order_month,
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
        {{ count_if('not items.is_cancelled') }} as units_sold,
        {{ count_if('items.is_returned and not items.is_cancelled') }} as units_returned,
        count(distinct case when not items.is_cancelled then items.order_id end) as order_count,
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
    {{ year_month('order_month') }} as year_month,
    round({{ dbt_utils.safe_divide('net_margin', 'net_revenue') }}, 4) as net_margin_pct,
    round({{ dbt_utils.safe_divide('units_returned', 'units_sold') }}, 4) as return_rate
from monthly
