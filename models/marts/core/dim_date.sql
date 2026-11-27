/*
  Calendar dimension, generated rather than sourced so every day exists
  even when nothing happened on it.
*/

with days as (

    select calendar_date
    from unnest(generate_date_array('2018-01-01', '2030-12-31', interval 1 day)) as calendar_date

)

select
    calendar_date as date_key,
    extract(year from calendar_date) as calendar_year,
    extract(quarter from calendar_date) as calendar_quarter,
    extract(month from calendar_date) as calendar_month,
    format_date('%B', calendar_date) as month_name,
    format_date('%Y-%m', calendar_date) as year_month,
    date_trunc(calendar_date, month) as month_start_date,
    date_trunc(calendar_date, isoweek) as week_start_date,
    extract(isoweek from calendar_date) as iso_week,
    extract(dayofweek from calendar_date) as day_of_week,
    format_date('%A', calendar_date) as day_name,
    extract(dayofweek from calendar_date) in (1, 7) as is_weekend
from days
