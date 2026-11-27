-- The source order header stores its own item count (num_of_item).
-- It must agree with the number of line items we actually have.

select
    order_id,
    item_count_reported,
    item_count
from {{ ref('fct_orders') }}
where item_count_reported != item_count
