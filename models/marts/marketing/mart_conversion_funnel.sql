/*
  Website conversion funnel. Grain: session month x traffic source x browser.

  Step counts are "sessions that reached at least this step", so each step
  is <= the one before it (tested). Rates are step-over-step and overall.
*/

with sessions as (

    select
        date_trunc(session_date, month) as session_month,
        coalesce(traffic_source, 'Unknown') as traffic_source,
        coalesce(browser, 'Unknown') as browser,
        funnel_step,
        is_logged_in
    from {{ ref('int_web_sessions') }}

),

funnel as (

    select
        session_month,
        traffic_source,
        browser,
        count(*) as sessions,
        countif(funnel_step >= 2) as product_view_sessions,
        countif(funnel_step >= 3) as cart_sessions,
        countif(funnel_step >= 4) as purchase_sessions,
        countif(is_logged_in) as logged_in_sessions
    from sessions
    group by session_month, traffic_source, browser

)

select
    *,
    round(safe_divide(product_view_sessions, sessions), 4) as visit_to_product_rate,
    round(safe_divide(cart_sessions, product_view_sessions), 4) as product_to_cart_rate,
    round(safe_divide(purchase_sessions, cart_sessions), 4) as cart_to_purchase_rate,
    round(safe_divide(purchase_sessions, sessions), 4) as overall_conversion_rate
from funnel
