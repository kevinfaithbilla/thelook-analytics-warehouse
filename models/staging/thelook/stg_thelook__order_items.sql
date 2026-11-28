with source as (

    select
        id,
        order_id,
        user_id,
        product_id,
        inventory_item_id,
        status,
        created_at,
        shipped_at,
        delivered_at,
        returned_at,
        sale_price
    from {{ source('thelook', 'order_items') }}

)

select
    cast(id as {{ dbt.type_int() }}) as order_item_id,
    cast(order_id as {{ dbt.type_int() }}) as order_id,
    cast(user_id as {{ dbt.type_int() }}) as customer_id,
    cast(product_id as {{ dbt.type_int() }}) as product_id,
    cast(inventory_item_id as {{ dbt.type_int() }}) as inventory_item_id,
    initcap(trim(status)) as item_status,
    created_at,
    shipped_at,
    delivered_at,
    returned_at,
    {{ to_money('sale_price') }} as sale_price
from source
