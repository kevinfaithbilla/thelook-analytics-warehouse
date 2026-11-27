-- A funnel can only narrow: each step must have no more sessions than the one before.

select *
from {{ ref('mart_conversion_funnel') }}
where
    product_view_sessions > sessions
    or cart_sessions > product_view_sessions
    or purchase_sessions > cart_sessions
