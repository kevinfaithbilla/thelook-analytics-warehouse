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
        date_trunc(date(created_at), month) as order_month
    from {{ ref('int_orders__summarized') }}
    where is_valid_order

),

as_of as (

    select date_trunc({{ as_of_date() }}, month) as as_of_month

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
        date_diff(order_months.order_month, history.cohort_month, month) as months_since_first_order,
        count(distinct order_months.customer_id) as active_customers
    from order_months
    inner join history
        on order_months.customer_id = history.customer_id
    group by history.cohort_month, months_since_first_order

),

grid as (

    select
        cohort_sizes.cohort_month,
        cohort_sizes.cohort_size,
        months_since_first_order
    from cohort_sizes
    cross join as_of
    cross join
        unnest(
            generate_array(0, date_diff(as_of.as_of_month, cohort_sizes.cohort_month, month))
        ) as months_since_first_order
    where cohort_sizes.cohort_month <= as_of.as_of_month

)

select
    grid.cohort_month,
    format_date('%Y-%m', grid.cohort_month) as cohort_label,
    grid.months_since_first_order,
    date_add(grid.cohort_month, interval grid.months_since_first_order month) as activity_month,
    grid.cohort_size,
    coalesce(activity.active_customers, 0) as active_customers,
    round(safe_divide(coalesce(activity.active_customers, 0), grid.cohort_size), 4) as retention_rate
from grid
left join activity
    on
        grid.cohort_month = activity.cohort_month
        and grid.months_since_first_order = activity.months_since_first_order
