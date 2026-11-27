/*
  Order items with product attributes, actual unit cost and the revenue
  rules used everywhere downstream:

    gross sale     = sale_price of every item that was not cancelled
    net sale       = gross sale minus returned items
    net cost       = unit cost of items in net sale
    net margin     = net sale - net cost

  Unit cost comes from the specific inventory unit that was sold; the
  catalogue cost is only a fallback.
*/

with order_items as (

    select * from {{ ref('stg_thelook__order_items') }}

),

inventory_items as (

    select
        inventory_item_id,
        unit_cost
    from {{ ref('stg_thelook__inventory_items') }}

),

products as (

    select
        product_id,
        unit_cost as catalogue_unit_cost,
        distribution_center_id
    from {{ ref('stg_thelook__products') }}

),

joined as (

    select
        order_items.order_item_id,
        order_items.order_id,
        order_items.customer_id,
        order_items.product_id,
        order_items.inventory_item_id,
        products.distribution_center_id,
        order_items.item_status,
        order_items.created_at,
        order_items.shipped_at,
        order_items.delivered_at,
        order_items.returned_at,
        order_items.sale_price,
        coalesce(inventory_items.unit_cost, products.catalogue_unit_cost) as unit_cost,
        order_items.item_status = 'Cancelled' as is_cancelled,
        order_items.item_status = 'Returned' or order_items.returned_at is not null as is_returned
    from order_items
    left join inventory_items
        on order_items.inventory_item_id = inventory_items.inventory_item_id
    left join products
        on order_items.product_id = products.product_id

)

select
    *,
    case when is_cancelled then 0 else sale_price end as gross_sale_amount,
    case when is_cancelled or is_returned then 0 else sale_price end as net_sale_amount,
    case when is_cancelled or is_returned then 0 else unit_cost end as net_cost_amount,
    case when is_cancelled or is_returned then 0 else sale_price - unit_cost end as net_margin_amount,
    -- Latest moment this row could have changed; drives incremental loads.
    -- Capped at now() because theLook generates some future-dated timestamps.
    least(
        greatest(
            created_at,
            coalesce(shipped_at, created_at),
            coalesce(delivered_at, created_at),
            coalesce(returned_at, created_at)
        ),
        current_timestamp()
    ) as last_changed_at
from joined
