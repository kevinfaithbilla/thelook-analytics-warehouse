with source as (

    select
        id,
        name,
        brand,
        category,
        department,
        sku,
        retail_price,
        cost,
        distribution_center_id
    from {{ source('thelook', 'products') }}

)

select
    cast(id as {{ dbt.type_int() }}) as product_id,
    trim(name) as product_name,
    coalesce(nullif(trim(brand), ''), 'Unknown') as brand,
    coalesce(nullif(trim(category), ''), 'Unknown') as category,
    coalesce(nullif(trim(department), ''), 'Unknown') as department,
    trim(sku) as sku,
    {{ to_money('retail_price') }} as retail_price,
    {{ to_money('cost') }} as unit_cost,
    cast(distribution_center_id as {{ dbt.type_int() }}) as distribution_center_id
from source
