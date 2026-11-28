/*
  Historical customer lifetime value. One row per purchasing customer.

  Value is measured, not predicted: lifetime net revenue (after returns)
  and lifetime net margin. clv_tier ranks customers into quartiles by net
  margin, the measure that reflects what a customer is actually worth.
*/

with history as (

    select * from {{ ref('int_customers__order_history') }}

),

customers as (

    select
        customer_id,
        customer_key,
        acquisition_channel,
        country,
        age_band,
        gender,
        signup_date
    from {{ ref('dim_customers') }}

),

as_of as (

    select {{ as_of_date() }} as as_of_date

),

clv as (

    select
        customers.customer_key,
        history.customer_id,
        customers.acquisition_channel,
        customers.country,
        customers.age_band,
        customers.gender,
        customers.signup_date,
        history.cohort_month,
        cast(history.first_order_at as date) as first_order_date,
        cast(history.last_order_at as date) as last_order_date,
        as_of.as_of_date,
        {{ dbt.datediff(
            'cast(history.first_order_at as date)',
            'as_of.as_of_date',
            'day'
        ) }} as customer_tenure_days,
        history.order_count,
        history.item_count,
        history.returned_order_count,
        history.lifetime_net_revenue,
        history.lifetime_net_margin,
        round({{ dbt_utils.safe_divide('history.lifetime_net_revenue', 'history.order_count') }}, 2) as avg_order_value,
        round(
            {{ dbt_utils.safe_divide('history.lifetime_net_margin', 'history.lifetime_net_revenue') }}, 4
        ) as lifetime_margin_pct
    from history
    inner join customers
        on history.customer_id = customers.customer_id
    cross join as_of

),

ranked as (

    select
        *,
        ntile(4) over (order by lifetime_net_margin asc, customer_id asc) as clv_quartile
    from clv

)

select
    *,
    case clv_quartile
        when 4 then 'Top 25%'
        when 3 then 'Upper-mid 25%'
        when 2 then 'Lower-mid 25%'
        else 'Bottom 25%'
    end as clv_tier
from ranked
