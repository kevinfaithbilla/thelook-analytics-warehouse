with source as (

    select
        id,
        product_id,
        created_at,
        sold_at,
        cost,
        product_distribution_center_id
    from {{ source('thelook', 'inventory_items') }}

)

select
    cast(id as {{ dbt.type_int() }}) as inventory_item_id,
    cast(product_id as {{ dbt.type_int() }}) as product_id,
    created_at as received_at,
    sold_at,
    {{ to_money('cost') }} as unit_cost,
    cast(product_distribution_center_id as {{ dbt.type_int() }}) as distribution_center_id
from source
