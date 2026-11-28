{{
    config(
        partition_by=date_partition('order_date_key'),
        cluster_by=cluster_keys(['order_date_key', 'customer_key', 'order_status'])
    )
}}

/*
  Order fact. Grain: one row per order.
  Totals are summed from fct_order_items' source, so they always reconcile
  (enforced by tests/singular/assert_order_totals_reconcile_with_items.sql).
*/

select
    order_id,
    {{ dbt_utils.generate_surrogate_key(['customer_id']) }} as customer_key,
    cast(created_at as date) as order_date_key,
    order_status,

    item_count,
    item_count_reported,
    order_total,
    gross_revenue,
    net_revenue,
    net_cost,
    net_margin,
    returned_item_count,
    cancelled_item_count,

    created_at,
    shipped_at,
    delivered_at,
    returned_at,
    round({{ timestamp_elapsed('created_at', 'shipped_at', 'minute') }} / 60.0, 2) as hours_to_ship,
    round({{ timestamp_elapsed('shipped_at', 'delivered_at', 'minute') }} / 1440.0, 2) as days_in_transit,

    is_valid_order,
    order_status = 'Cancelled' as is_cancelled,
    order_status = 'Returned' as is_returned
from {{ ref('int_orders__summarized') }}
