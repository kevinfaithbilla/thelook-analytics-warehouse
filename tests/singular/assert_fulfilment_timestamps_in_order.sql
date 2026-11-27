-- An order cannot ship before it is placed or be delivered before it ships.

select
    order_id,
    created_at,
    shipped_at,
    delivered_at
from {{ ref('fct_orders') }}
where
    shipped_at < created_at
    or delivered_at < shipped_at
