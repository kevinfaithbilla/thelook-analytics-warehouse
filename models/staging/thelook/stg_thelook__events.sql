/*
  Web clickstream. ip_address is dropped (not needed downstream).
  user_id is null for visitors who are not logged in.
*/

with source as (

    select
        id,
        user_id,
        session_id,
        sequence_number,
        created_at,
        event_type,
        uri,
        traffic_source,
        browser,
        city,
        state
    from {{ source('thelook', 'events') }}

)

select
    cast(id as {{ dbt.type_int() }}) as event_id,
    cast(user_id as {{ dbt.type_int() }}) as customer_id,
    session_id,
    cast(sequence_number as {{ dbt.type_int() }}) as sequence_number,
    created_at,
    lower(trim(event_type)) as event_type,
    uri,
    trim(traffic_source) as traffic_source,
    trim(browser) as browser,
    trim(city) as city,
    trim(state) as state
from source
