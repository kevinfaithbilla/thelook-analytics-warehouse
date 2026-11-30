-- =====================================================================
-- Measure what two BigQuery -> Snowflake dialect traps would have done
-- to THIS data, if the models had been ported without the macros in
-- macros/cross_db.sql. Read-only; runs on THELOOK.RAW (the same rows the
-- dbt models read). Results are quoted in README.md.
-- =====================================================================
use role thelook_transformer;
use warehouse thelook_wh;

-- 1. Elapsed time. Snowflake DATEDIFF counts unit BOUNDARIES crossed;
--    BigQuery TIMESTAMP_DIFF counts whole units ELAPSED. rows_that_differ
--    = rows where the naive port would give a different number.
-- 2. Money. Snowflake NUMERIC without precision is NUMBER(38,0).
select 'orders: shipped_at vs created_at (minutes)' as check_name,
       count(*) as rows_checked,
       count_if(datediff(minute, created_at, shipped_at)
                <> trunc(datediff(microsecond, created_at, shipped_at) / 60000000)) as rows_that_differ,
       count_if(second(created_at) <> second(shipped_at)
                or extract(nanosecond from created_at) <> extract(nanosecond from shipped_at)) as rows_not_whole_minutes_apart,
       null as total_as_numeric,
       null as total_as_number_38_2
from thelook.raw.orders where shipped_at is not null
union all
select 'orders: delivered_at vs shipped_at (minutes)',
       count(*),
       count_if(datediff(minute, shipped_at, delivered_at)
                <> trunc(datediff(microsecond, shipped_at, delivered_at) / 60000000)),
       count_if(second(shipped_at) <> second(delivered_at)
                or extract(nanosecond from shipped_at) <> extract(nanosecond from delivered_at)),
       null, null
from thelook.raw.orders where delivered_at is not null
union all
select 'events: consecutive events in a session (seconds)',
       count(*),
       count_if(datediff(second, prev_at, created_at)
                <> trunc(datediff(microsecond, prev_at, created_at) / 1000000)),
       null, null, null
from (
    select created_at, lag(created_at) over (partition by session_id order by sequence_number) as prev_at
    from thelook.raw.events
)
where prev_at is not null
union all
select 'order_items: sale_price as NUMERIC vs NUMBER(38,2)',
       count(*),
       count_if(cast(round(sale_price, 2) as numeric) <> cast(round(sale_price, 2) as number(38, 2))),
       null,
       sum(cast(round(sale_price, 2) as numeric)),
       sum(cast(round(sale_price, 2) as number(38, 2)))
from thelook.raw.order_items;
