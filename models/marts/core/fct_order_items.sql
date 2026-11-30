{{
    config(
        materialized=fact_materialization(),
        unique_key='order_item_id',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        partition_by=date_partition('order_date_key'),
        cluster_by=cluster_keys(['order_date_key', 'product_key', 'customer_key'])
    )
}}

/*
  Order line fact. Grain: one row per item sold.

  Sandbox (default): rebuilt in full as a table.
  Billing enabled + --vars '{use_incremental: true}': incremental MERGE on
  order_item_id. Items change after they are created (shipped, delivered,
  returned), so new loads pick up every row whose last_changed_at is within
  `incremental_lookback_days` of the newest change already loaded.
*/

with items as (

    select * from {{ ref('int_order_items__enriched') }}

    {% if is_incremental() %}
        where last_changed_at >= (
            select {{ subtract_days('max(last_changed_at)', var('incremental_lookback_days')) }}
            from {{ this }}
        )
    {% endif %}

)

select
    order_item_id,
    order_id,
    {{ dbt_utils.generate_surrogate_key(['customer_id']) }} as customer_key,
    {{ dbt_utils.generate_surrogate_key(['product_id']) }} as product_key,
    {{ dbt_utils.generate_surrogate_key(['distribution_center_id']) }} as distribution_center_key,
    inventory_item_id,
    cast(created_at as date) as order_date_key,
    item_status,

    sale_price,
    unit_cost,
    gross_sale_amount,
    net_sale_amount,
    net_cost_amount,
    net_margin_amount,

    is_cancelled,
    is_returned,

    created_at,
    shipped_at,
    delivered_at,
    returned_at,
    last_changed_at
from items
