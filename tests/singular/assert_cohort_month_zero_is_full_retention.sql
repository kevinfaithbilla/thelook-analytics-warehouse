-- By definition every customer is active in the month of their first order,
-- so month 0 of every cohort must show 100% retention, and no later month
-- can exceed the cohort size.

select
    cohort_month,
    months_since_first_order,
    cohort_size,
    active_customers
from {{ ref('mart_cohort_retention') }}
where
    (months_since_first_order = 0 and active_customers != cohort_size)
    or active_customers > cohort_size
