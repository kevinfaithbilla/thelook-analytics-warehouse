-- Quick profile of the public source: row counts and date ranges.
-- Compile with `dbt compile -s source_profile` and paste into the BigQuery
-- console; the console shows bytes to be scanned before you run it.

select
    'orders' as table_name,
    count(*) as row_count,
    min(created_at) as min_created_at,
    max(created_at) as max_created_at
from {{ source('thelook', 'orders') }}

union all

select
    'order_items' as table_name,
    count(*) as row_count,
    min(created_at) as min_created_at,
    max(created_at) as max_created_at
from {{ source('thelook', 'order_items') }}

union all

select
    'users' as table_name,
    count(*) as row_count,
    min(created_at) as min_created_at,
    max(created_at) as max_created_at
from {{ source('thelook', 'users') }}

union all

select
    'events' as table_name,
    count(*) as row_count,
    min(created_at) as min_created_at,
    max(created_at) as max_created_at
from {{ source('thelook', 'events') }}

union all

select
    'inventory_items' as table_name,
    count(*) as row_count,
    min(created_at) as min_created_at,
    max(created_at) as max_created_at
from {{ source('thelook', 'inventory_items') }}
