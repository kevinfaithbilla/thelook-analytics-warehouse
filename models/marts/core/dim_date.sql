/*
  Calendar dimension, generated rather than sourced so every day exists
  even when nothing happened on it. 2018-01-01 to 2030-12-31 inclusive.
  (A portable replacement for BigQuery's UNNEST(GENERATE_DATE_ARRAY(...)).)

  Day/month names and week numbering go through macros in
  macros/cross_db.sql because BigQuery and Snowflake format and number
  them differently.
*/

{#- Day count worked out in Jinja, so compiling needs no warehouse query. -#}
{%- set first_day = modules.datetime.date(2018, 1, 1) -%}
{%- set day_count = (modules.datetime.date(2031, 1, 1) - first_day).days -%}

with day_numbers as (

    {{ dbt_utils.generate_series(upper_bound=day_count) }}

),

calendar as (

    -- generated_number is FLOAT64 on BigQuery (built with POWER()); INTERVAL needs an integer.
    select
        cast(
            {{ dbt.dateadd(
                'day',
                'cast(generated_number - 1 as ' ~ dbt.type_int() ~ ')',
                "cast('" ~ first_day ~ "' as date)"
            ) }} as date
        ) as calendar_date
    from day_numbers

)

select
    calendar_date as date_key,
    extract(year from calendar_date) as calendar_year,
    extract(quarter from calendar_date) as calendar_quarter,
    extract(month from calendar_date) as calendar_month,
    {{ month_name('calendar_date') }} as month_name,
    {{ year_month('calendar_date') }} as year_month,
    {{ month_start('calendar_date') }} as month_start_date,
    {{ iso_week_start('calendar_date') }} as week_start_date,
    {{ iso_week('calendar_date') }} as iso_week,
    {{ day_of_week('calendar_date') }} as day_of_week,
    {{ day_name('calendar_date') }} as day_name,
    {{ day_of_week('calendar_date') }} in (1, 7) as is_weekend
from calendar
