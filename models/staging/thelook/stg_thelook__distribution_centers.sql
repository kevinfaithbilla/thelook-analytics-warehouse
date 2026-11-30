with source as (

    select
        id,
        name,
        latitude,
        longitude
    from {{ source('thelook', 'distribution_centers') }}

)

select
    cast(id as {{ dbt.type_int() }}) as distribution_center_id,
    trim(name) as distribution_center_name,
    latitude,
    longitude
from source
