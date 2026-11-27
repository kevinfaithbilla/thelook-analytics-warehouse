{#
  Small helpers shared by several models.
#}

{# Money: round to cents and store as NUMERIC (exact decimal), never FLOAT. #}
{% macro to_money(expression) -%}
    cast(round({{ expression }}, 2) as numeric)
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
        date('{{ var("as_of_date") }}')
    {%- else -%}
        (select max(date(created_at)) from {{ ref('stg_thelook__orders') }})
    {%- endif -%}
{%- endmacro %}
