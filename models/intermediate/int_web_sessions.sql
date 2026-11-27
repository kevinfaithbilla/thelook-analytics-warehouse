/*
  Web sessions built from the event stream. One row per session_id.

  funnel_step is the furthest step the session reached:
    1 = visited, 2 = viewed a product, 3 = added to cart, 4 = purchased
  Using "furthest step reached" makes the funnel monotonic by definition:
  a purchasing session also counts as a cart session and a product-view
  session, even if an intermediate event is missing from the log.
*/

with events as (

    select
        session_id,
        customer_id,
        created_at,
        sequence_number,
        event_type,
        traffic_source,
        browser
    from {{ ref('stg_thelook__events') }}

),

sessions as (

    select
        session_id,
        max(customer_id) as customer_id,
        min(created_at) as session_started_at,
        max(created_at) as session_ended_at,
        count(*) as event_count,
        -- attributes of the first event in the session
        array_agg(traffic_source ignore nulls order by sequence_number limit 1)[safe_offset(0)] as traffic_source,
        array_agg(browser ignore nulls order by sequence_number limit 1)[safe_offset(0)] as browser,
        array_agg(event_type ignore nulls order by sequence_number limit 1)[safe_offset(0)] as landing_event_type,
        logical_or(event_type = 'product') as has_product_view,
        logical_or(event_type = 'cart') as has_cart,
        logical_or(event_type = 'purchase') as has_purchase,
        logical_or(event_type = 'cancel') as has_cancel
    from events
    group by session_id

)

select
    *,
    date(session_started_at) as session_date,
    customer_id is not null as is_logged_in,
    timestamp_diff(session_ended_at, session_started_at, second) as session_duration_seconds,
    case
        when has_purchase then 4
        when has_cart then 3
        when has_product_view then 2
        else 1
    end as funnel_step
from sessions
