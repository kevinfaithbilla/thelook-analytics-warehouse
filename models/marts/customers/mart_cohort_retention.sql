/*
  Monthly cohort retention. Grain: cohort_month x months_since_first_order.

  A cohort is every customer whose first valid order was in that month.
  A customer is "active" in a month if they placed a valid order in it.
  The grid is dense: months with no returning customers show 0, not a gap,
  up to the as-of month.
*/

with history as (

    select
        customer_id,
        cohort_month
    from {{ ref('int_customers__order_history') }}

),

order_months as (

    select distinct
        customer_id,
        {{ month_start('cast(created_at as date)') }} as order_month
    from {{ ref('int_orders__summarized') }}
    where is_valid_order

),

as_of as (

    select {{ month_start(as_of_date()) }} as as_of_month

),

cohort_sizes as (

    select
        cohort_month,
        count(*) as cohort_size
    from history
    group by cohort_month

),

activity as (

    select
        history.cohort_month,
        {{ dbt.datediff(
            'history.cohort_month',
            'order_months.order_month',
            'month'
        ) }} as months_since_first_order,
        count(distinct order_months.customer_id) as active_customers
    from order_months
    inner join history
        on order_months.customer_id = history.customer_id
    group by history.cohort_month, months_since_first_order

),

-- Month offsets 0..599 (50 years), far more than theLook spans. A portable
-- replacement for BigQuery's UNNEST(GENERATE_ARRAY(...)). generate_series
-- builds numbers with POWER(), which is FLOAT64 on BigQuery, hence the cast.
month_offsets as (

    select cast(generated_number - 1 as {{ dbt.type_int() }}) as months_since_first_order
    from ({{ dbt_utils.generate_series(upper_bound=600) }}) as series

),

grid as (

    select
        cohort_sizes.cohort_month,
        cohort_sizes.cohort_size,
        month_offsets.months_since_first_order
    from cohort_sizes
    cross join as_of
    cross join month_offsets
    where
        cohort_sizes.cohort_month <= as_of.as_of_month
        and month_offsets.months_since_first_order
        <= {{ dbt.datediff('cohort_sizes.cohort_month', 'as_of.as_of_month', 'month') }}

)

select
    grid.cohort_month,
    {{ year_month('grid.cohort_month') }} as cohort_label,
    grid.months_since_first_order,
    {{ add_months('grid.months_since_first_order', 'grid.cohort_month') }} as activity_month,
    grid.cohort_size,
    coalesce(activity.active_customers, 0) as active_customers,
    round(
        {{ dbt_utils.safe_divide('coalesce(activity.active_customers, 0)', 'grid.cohort_size') }}, 4
    ) as retention_rate
from grid
left join activity
    on
        grid.cohort_month = activity.cohort_month
        and grid.months_since_first_order = activity.months_since_first_order
