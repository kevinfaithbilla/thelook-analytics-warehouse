-- Every customer with a valid order must appear exactly once in both the
-- RFM and CLV marts (no one dropped by a join).

with purchasers as (

    select customer_key
    from {{ ref('dim_customers') }}
    where is_purchaser

)

select
    purchasers.customer_key,
    rfm.customer_key is null as missing_from_rfm,
    clv.customer_key is null as missing_from_clv
from purchasers
left join {{ ref('mart_customer_rfm') }} as rfm
    on purchasers.customer_key = rfm.customer_key
left join {{ ref('mart_customer_lifetime_value') }} as clv
    on purchasers.customer_key = clv.customer_key
where rfm.customer_key is null or clv.customer_key is null
