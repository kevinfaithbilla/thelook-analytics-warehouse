/*
  Customers. Name, email and street address are deliberately NOT selected:
  the marts never need them, so personal data stays out of the warehouse
  (good practice even though theLook's people are synthetic).
*/

with source as (

    select
        id,
        age,
        gender,
        city,
        state,
        postal_code,
        country,
        latitude,
        longitude,
        traffic_source,
        created_at
    from {{ source('thelook', 'users') }}

)

select
    cast(id as {{ dbt.type_int() }}) as customer_id,
    cast(age as {{ dbt.type_int() }}) as age,
    upper(trim(gender)) as gender,
    trim(city) as city,
    trim(state) as state,
    trim(postal_code) as postal_code,
    trim(country) as country,
    latitude,
    longitude,
    trim(traffic_source) as acquisition_channel,
    created_at as signed_up_at
from source
