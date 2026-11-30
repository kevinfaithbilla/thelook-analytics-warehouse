{{
    config(
        materialized=fact_materialization(),
        unique_key='event_id',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        partition_by=date_partition('event_date_key', 'day'),
        cluster_by=cluster_keys(['event_date_key', 'event_type', 'traffic_source'])
    )
}}

/*
  Web event fact. Grain: one row per clickstream event.
  customer_key is null for anonymous (not logged in) visitors.

  Billing enabled + use_incremental: only events newer than the latest
  loaded event (minus a small lookback for late arrivals) are merged in.
*/

with events as (

    select * from {{ ref('stg_thelook__events') }}

    {% if is_incremental() %}
        where created_at >= (
            select {{ subtract_days('max(created_at)', var('incremental_lookback_days')) }}
            from {{ this }}
        )
    {% endif %}

)

select
    event_id,
    session_id,
    case
        when customer_id is not null
            then {{ dbt_utils.generate_surrogate_key(['customer_id']) }}
    end as customer_key,
    cast(created_at as date) as event_date_key,
    created_at,
    sequence_number,
    event_type,
    traffic_source,
    browser,
    city,
    state,
    uri
from events
