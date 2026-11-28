{{ config(cluster_by=cluster_keys(['department', 'category'])) }}

/*
  Product dimension. One row per product.
*/

select
    {{ dbt_utils.generate_surrogate_key(['product_id']) }} as product_key,
    product_id,
    product_name,
    brand,
    category,
    department,
    sku,
    retail_price,
    unit_cost as catalogue_unit_cost,
    round({{ dbt_utils.safe_divide('retail_price - unit_cost', 'retail_price') }}, 4) as list_margin_pct,
    {{ dbt_utils.generate_surrogate_key(['distribution_center_id']) }} as distribution_center_key,
    distribution_center_id
from {{ ref('stg_thelook__products') }}
