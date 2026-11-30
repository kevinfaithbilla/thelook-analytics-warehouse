{#
  Small helpers shared by several models.
#}

{#
  Money: round to cents and store as an exact decimal, never FLOAT.
  money_type() is NUMERIC on BigQuery and NUMBER(38,2) on Snowflake
  (see macros/cross_db.sql for why plain NUMERIC is wrong on Snowflake).
#}
{% macro to_money(expression) -%}
    cast(round({{ expression }}, 2) as {{ money_type() }})
{%- endmacro %}


{#
  Partition spec for date-grained facts. Returns none unless the
  enable_partitioning var is true (billing-enabled projects only; see
  dbt_project.yml for why partitioning is unsafe on the sandbox).
#}
{% macro date_partition(field, granularity='month') -%}
    {%- if var('enable_partitioning') -%}
        {{ return({'field': field, 'data_type': 'date', 'granularity': granularity}) }}
    {%- else -%}
        {{ return(none) }}
    {%- endif -%}
{%- endmacro %}


{# Materialization for large facts: incremental only when billing allows DML. #}
{% macro fact_materialization() -%}
    {{ return('incremental' if var('use_incremental') else 'table') }}
{%- endmacro %}


{#
  The "as of" date for recency and tenure metrics. Defaults to the latest
  order date in the data so results are reproducible.
#}
{% macro as_of_date() -%}
    {%- if var('as_of_date') -%}
        cast('{{ var("as_of_date") }}' as date)
    {%- else -%}
        (select max(cast(created_at as date)) from {{ ref('stg_thelook__orders') }})
    {%- endif -%}
{%- endmacro %}
