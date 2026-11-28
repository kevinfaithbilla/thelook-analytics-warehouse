{#
  Cross-database helpers. The SAME models build on BigQuery and Snowflake;
  every place the two SQL dialects differ goes through one of these macros.

  Where dbt already ships a portable macro (dbt.datediff, dbt.bool_or,
  dbt.type_int, dbt.type_string, dbt_utils.safe_divide, dbt_utils.date_spine,
  dbt_utils.generate_series) the models call it directly. The macros below
  cover what dbt does not, or where dbt's version changes a column type.

  Each macro dispatches to bigquery__ / snowflake__ implementations. The
  BigQuery versions are exactly the SQL the models used before the port, so
  BigQuery output is unchanged. README.md ("Dialect differences") explains
  why each one exists.
#}


{# ------------------------------------------------------------------ #}
{# Types                                                              #}
{# ------------------------------------------------------------------ #}

{#
  Exact decimal for money. BigQuery NUMERIC has 9 decimal places.
  Snowflake NUMERIC with no precision means NUMBER(38,0): an integer, which
  would silently round every price to whole dollars.
#}
{% macro money_type() -%}
    {{ return(adapter.dispatch('money_type', 'thelook_warehouse')()) }}
{%- endmacro %}

{% macro bigquery__money_type() -%}numeric{%- endmacro %}
{% macro snowflake__money_type() -%}number(38, 2){%- endmacro %}
{% macro default__money_type() -%}numeric(38, 2){%- endmacro %}


{# ------------------------------------------------------------------ #}
{# Aggregates                                                         #}
{# ------------------------------------------------------------------ #}

{# Count rows where a condition is true: COUNTIF vs COUNT_IF. #}
{% macro count_if(condition) -%}
    {{ return(adapter.dispatch('count_if', 'thelook_warehouse')(condition)) }}
{%- endmacro %}

{% macro bigquery__count_if(condition) -%}countif({{ condition }}){%- endmacro %}
{% macro snowflake__count_if(condition) -%}count_if({{ condition }}){%- endmacro %}
{% macro default__count_if(condition) -%}sum(case when {{ condition }} then 1 else 0 end){%- endmacro %}


{#
  First non-null string value in a group, ordered by order_by.
  BigQuery: ARRAY_AGG(... IGNORE NULLS ORDER BY ... LIMIT 1)[SAFE_OFFSET(0)].
  Snowflake: ARRAY_AGG drops NULLs by itself, ordering uses WITHIN GROUP,
  and the element comes back as VARIANT, so it is cast back to text.
#}
{% macro first_non_null_string(column, order_by) -%}
    {{ return(adapter.dispatch('first_non_null_string', 'thelook_warehouse')(column, order_by)) }}
{%- endmacro %}

{% macro bigquery__first_non_null_string(column, order_by) -%}
    array_agg({{ column }} ignore nulls order by {{ order_by }} limit 1)[safe_offset(0)]
{%- endmacro %}

{% macro snowflake__first_non_null_string(column, order_by) -%}
    cast(get(array_agg({{ column }}) within group (order by {{ order_by }}), 0) as varchar)
{%- endmacro %}


{# ------------------------------------------------------------------ #}
{# Dates and timestamps                                               #}
{# ------------------------------------------------------------------ #}

{#
  First day of the month, always returned as DATE.
  dbt.date_trunc returns a TIMESTAMP on BigQuery (it casts the input to
  timestamp), which would change the column type, so the result is cast.
#}
{% macro month_start(date_expression) -%}
    cast({{ dbt.date_trunc('month', date_expression) }} as date)
{%- endmacro %}


{# date + n months, always returned as DATE (dbt.dateadd gives DATETIME on BigQuery). #}
{% macro add_months(months, date_expression) -%}
    cast({{ dbt.dateadd('month', months, date_expression) }} as date)
{%- endmacro %}


{#
  Whole units of time elapsed between two timestamps (truncated), e.g. the
  number of full minutes between order and shipment.

  BigQuery TIMESTAMP_DIFF counts whole units elapsed.
  Snowflake DATEDIFF counts unit BOUNDARIES crossed: 10:00:59 -> 10:01:00 is
  1 minute in Snowflake and 0 in BigQuery. To get BigQuery's meaning on
  Snowflake, take the exact difference in microseconds and truncate.
#}
{% macro timestamp_elapsed(start_timestamp, end_timestamp, unit) -%}
    {{ return(adapter.dispatch('timestamp_elapsed', 'thelook_warehouse')(start_timestamp, end_timestamp, unit)) }}
{%- endmacro %}

{% macro bigquery__timestamp_elapsed(start_timestamp, end_timestamp, unit) -%}
    timestamp_diff({{ end_timestamp }}, {{ start_timestamp }}, {{ unit }})
{%- endmacro %}

{% macro snowflake__timestamp_elapsed(start_timestamp, end_timestamp, unit) -%}
    {%- set micros = {'second': 1000000, 'minute': 60000000, 'hour': 3600000000, 'day': 86400000000}[unit] -%}
    cast(trunc(datediff(microsecond, {{ start_timestamp }}, {{ end_timestamp }}) / {{ micros }}) as integer)
{%- endmacro %}


{# The current time in UTC, as the same type as the source timestamps. #}
{% macro utc_now() -%}
    {{ return(adapter.dispatch('utc_now', 'thelook_warehouse')()) }}
{%- endmacro %}

{% macro bigquery__utc_now() -%}current_timestamp(){%- endmacro %}

{#
  Snowflake CURRENT_TIMESTAMP() is TIMESTAMP_LTZ (session time zone) and
  dbt.current_timestamp() is TIMESTAMP_TZ; the raw data is TIMESTAMP_NTZ in
  UTC. SYSDATE() is the current UTC time as TIMESTAMP_NTZ.
#}
{% macro snowflake__utc_now() -%}sysdate(){%- endmacro %}


{# timestamp - n days, for incremental lookback windows. #}
{% macro subtract_days(timestamp_expression, days) -%}
    {{ return(adapter.dispatch('subtract_days', 'thelook_warehouse')(timestamp_expression, days)) }}
{%- endmacro %}

{% macro bigquery__subtract_days(timestamp_expression, days) -%}
    timestamp_sub({{ timestamp_expression }}, interval {{ days }} day)
{%- endmacro %}

{% macro snowflake__subtract_days(timestamp_expression, days) -%}
    dateadd(day, -{{ days }}, {{ timestamp_expression }})
{%- endmacro %}


{# 'YYYY-MM' label. #}
{% macro year_month(date_expression) -%}
    {{ return(adapter.dispatch('year_month', 'thelook_warehouse')(date_expression)) }}
{%- endmacro %}

{% macro bigquery__year_month(date_expression) -%}format_date('%Y-%m', {{ date_expression }}){%- endmacro %}
{% macro snowflake__year_month(date_expression) -%}to_char({{ date_expression }}, 'YYYY-MM'){%- endmacro %}


{# Full month name ("January"). Snowflake MONTHNAME() only gives "Jan". #}
{% macro month_name(date_expression) -%}
    {{ return(adapter.dispatch('month_name', 'thelook_warehouse')(date_expression)) }}
{%- endmacro %}

{% macro bigquery__month_name(date_expression) -%}format_date('%B', {{ date_expression }}){%- endmacro %}
{% macro snowflake__month_name(date_expression) -%}to_char({{ date_expression }}, 'MMMM'){%- endmacro %}


{#
  Full day name ("Monday"). Snowflake DAYNAME() only gives "Mon" and has no
  full-day-name format element, so it is mapped from the ISO day number.
#}
{% macro day_name(date_expression) -%}
    {{ return(adapter.dispatch('day_name', 'thelook_warehouse')(date_expression)) }}
{%- endmacro %}

{% macro bigquery__day_name(date_expression) -%}format_date('%A', {{ date_expression }}){%- endmacro %}

{% macro snowflake__day_name(date_expression) -%}
    decode(
        dayofweekiso({{ date_expression }}),
        1, 'Monday', 2, 'Tuesday', 3, 'Wednesday', 4, 'Thursday',
        5, 'Friday', 6, 'Saturday', 7, 'Sunday'
    )
{%- endmacro %}


{#
  Day of week with BigQuery's numbering: 1 = Sunday ... 7 = Saturday.
  Snowflake DAYOFWEEK depends on the WEEK_START session parameter (default:
  0 = Sunday ... 6 = Saturday), so it is derived from the ISO day instead,
  which does not depend on any setting.
#}
{% macro day_of_week(date_expression) -%}
    {{ return(adapter.dispatch('day_of_week', 'thelook_warehouse')(date_expression)) }}
{%- endmacro %}

{% macro bigquery__day_of_week(date_expression) -%}extract(dayofweek from {{ date_expression }}){%- endmacro %}
{% macro snowflake__day_of_week(date_expression) -%}(mod(dayofweekiso({{ date_expression }}), 7) + 1){%- endmacro %}


{# ISO week number. #}
{% macro iso_week(date_expression) -%}
    {{ return(adapter.dispatch('iso_week', 'thelook_warehouse')(date_expression)) }}
{%- endmacro %}

{% macro bigquery__iso_week(date_expression) -%}extract(isoweek from {{ date_expression }}){%- endmacro %}
{% macro snowflake__iso_week(date_expression) -%}weekiso({{ date_expression }}){%- endmacro %}


{# Monday of the ISO week. Snowflake DATE_TRUNC('week') depends on WEEK_START. #}
{% macro iso_week_start(date_expression) -%}
    {{ return(adapter.dispatch('iso_week_start', 'thelook_warehouse')(date_expression)) }}
{%- endmacro %}

{% macro bigquery__iso_week_start(date_expression) -%}date_trunc({{ date_expression }}, isoweek){%- endmacro %}

{% macro snowflake__iso_week_start(date_expression) -%}
    dateadd(day, 1 - dayofweekiso({{ date_expression }}), {{ date_expression }})
{%- endmacro %}


{# ------------------------------------------------------------------ #}
{# Physical design                                                    #}
{# ------------------------------------------------------------------ #}

{#
  Clustering keys. On BigQuery clustering is free and cuts bytes scanned.
  On Snowflake a clustering key turns on Automatic Clustering, a background
  service billed in credits; tables this small are already well pruned by
  micro-partitions, so no key is set there.
#}
{% macro cluster_keys(columns) -%}
    {{ return(adapter.dispatch('cluster_keys', 'thelook_warehouse')(columns)) }}
{%- endmacro %}

{% macro bigquery__cluster_keys(columns) -%}
    {{ return(columns) }}
{%- endmacro %}

{% macro default__cluster_keys(columns) -%}
    {{ return(none) }}
{%- endmacro %}


{# ------------------------------------------------------------------ #}
{# Housekeeping                                                       #}
{# ------------------------------------------------------------------ #}

{#
  Drop the schemas/datasets one build created (target schema + each custom
  schema suffix). Used by CI to clean up after a pull-request build:
    dbt run-operation drop_build_schemas --target snowflake
#}
{% macro drop_build_schemas(suffixes=['staging', 'intermediate', 'core', 'analytics']) %}
    {% for suffix in suffixes %}
        {% set relation = api.Relation.create(database=target.database, schema=target.schema ~ '_' ~ suffix) %}
        {% do log('Dropping ' ~ relation, info=true) %}
        {% do adapter.drop_schema(relation) %}
    {% endfor %}
{% endmacro %}
