with source as (

    select
        order_id,
        user_id,
        status,
        created_at,
        shipped_at,
        delivered_at,
        returned_at,
        num_of_item
    from {{ source('thelook', 'orders') }}

)

select
    cast(order_id as {{ dbt.type_int() }}) as order_id,
    cast(user_id as {{ dbt.type_int() }}) as customer_id,
    initcap(trim(status)) as order_status,
    created_at,
    shipped_at,
    delivered_at,
    returned_at,
    cast(num_of_item as {{ dbt.type_int() }}) as item_count_reported
from source
