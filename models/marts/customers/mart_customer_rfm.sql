/*
  RFM segmentation. One row per purchasing customer.

  R (recency)   days since last valid order -> quintile, 5 = most recent
  F (frequency) number of valid orders      -> fixed bands (see below)
  M (monetary)  lifetime net revenue        -> quintile, 5 = highest

  Frequency uses fixed bands instead of quintiles: most customers have 1-2
  orders, and quintiles would split identical order counts into different
  scores arbitrarily.
*/

with history as (

    select
        customer_id,
        last_order_at,
        order_count,
        lifetime_net_revenue
    from {{ ref('int_customers__order_history') }}

),

as_of as (

    select {{ as_of_date() }} as as_of_date

),

base as (

    select
        history.customer_id,
        as_of.as_of_date,
        {{ dbt.datediff(
            'cast(history.last_order_at as date)',
            'as_of.as_of_date',
            'day'
        ) }} as recency_days,
        history.order_count as frequency,
        history.lifetime_net_revenue as monetary
    from history
    cross join as_of

),

scored as (

    select
        *,
        ntile(5) over (order by recency_days desc, customer_id asc) as r_score,
        case
            when frequency >= 5 then 5
            when frequency = 4 then 4
            when frequency = 3 then 3
            when frequency = 2 then 2
            else 1
        end as f_score,
        ntile(5) over (order by monetary asc, customer_id asc) as m_score
    from base

)

select
    {{ dbt_utils.generate_surrogate_key(['customer_id']) }} as customer_key,
    customer_id,
    as_of_date,
    recency_days,
    frequency,
    monetary,
    r_score,
    f_score,
    m_score,
    concat(
        cast(r_score as {{ dbt.type_string() }}),
        cast(f_score as {{ dbt.type_string() }}),
        cast(m_score as {{ dbt.type_string() }})
    ) as rfm_code,
    {{ rfm_segment('r_score', 'f_score') }} as rfm_segment
from scored
