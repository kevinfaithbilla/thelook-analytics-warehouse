{{ config(cluster_by=cluster_keys(['country', 'acquisition_channel'])) }}

/*
  Customer dimension (SCD type 1: current attributes only).
  One row per registered customer, purchasers or not.
*/

with customers as (

    select * from {{ ref('stg_thelook__users') }}

),

history as (

    select
        customer_id,
        first_order_at,
        last_order_at,
        cohort_month,
        order_count
    from {{ ref('int_customers__order_history') }}

)

select
    {{ dbt_utils.generate_surrogate_key(['customers.customer_id']) }} as customer_key,
    customers.customer_id,
    customers.age,
    case
        when customers.age < 18 then 'Under 18'
        when customers.age < 25 then '18-24'
        when customers.age < 35 then '25-34'
        when customers.age < 45 then '35-44'
        when customers.age < 55 then '45-54'
        when customers.age < 65 then '55-64'
        else '65+'
    end as age_band,
    customers.gender,
    customers.city,
    customers.state,
    customers.postal_code,
    customers.country,
    customers.latitude,
    customers.longitude,
    customers.acquisition_channel,
    cast(customers.signed_up_at as date) as signup_date,
    cast(history.first_order_at as date) as first_order_date,
    cast(history.last_order_at as date) as last_order_date,
    history.cohort_month,
    coalesce(history.order_count, 0) as lifetime_order_count,
    history.customer_id is not null as is_purchaser
from customers
left join history
    on customers.customer_id = history.customer_id
