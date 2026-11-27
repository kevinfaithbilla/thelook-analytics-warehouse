/*
  Distribution centre dimension. One row per warehouse.
*/

select
    {{ dbt_utils.generate_surrogate_key(['distribution_center_id']) }} as distribution_center_key,
    distribution_center_id,
    distribution_center_name,
    latitude,
    longitude
from {{ ref('stg_thelook__distribution_centers') }}
