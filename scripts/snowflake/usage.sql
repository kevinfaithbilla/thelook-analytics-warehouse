-- =====================================================================
-- Measured cost of the warehouse: credits actually billed.
-- ACCOUNT_USAGE views lag by up to ~3 hours, so run this a few hours
-- after a build. Needs ACCOUNTADMIN (or a role granted IMPORTED
-- PRIVILEGES on the SNOWFLAKE database).
-- =====================================================================

use role accountadmin;

-- Credits per hour for THELOOK_WH (compute + cloud services)
select
    start_time,
    end_time,
    credits_used_compute,
    credits_used_cloud_services,
    credits_used
from snowflake.account_usage.warehouse_metering_history
where warehouse_name = 'THELOOK_WH'
order by start_time desc;

-- Every dbt query (tagged thelook_dbt in profiles.yml): count, time, bytes
select
    date_trunc('hour', start_time) as hour,
    count(*) as queries,
    round(sum(total_elapsed_time) / 1000, 1) as elapsed_seconds,
    sum(bytes_scanned) as bytes_scanned
from snowflake.account_usage.query_history
where query_tag = 'thelook_dbt'
group by 1
order by 1 desc;
