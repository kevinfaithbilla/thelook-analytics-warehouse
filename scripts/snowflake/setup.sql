-- =====================================================================
-- theLook warehouse: one-time Snowflake setup
-- =====================================================================
-- Run in a Snowsight SQL worksheet, signed in as your own (trial) user,
-- with "Run All" (Cmd+Shift+Enter). Safe to re-run: every statement is
-- CREATE ... IF NOT EXISTS or an idempotent GRANT/ALTER.
--
-- Before running: replace YOUR_SNOWSIGHT_USERNAME (2 places, section 4)
-- with the exact output of  select current_user();  keeping the double
-- quotes. Trial accounts often create the first user in lower case
-- (e.g. "kevinbillaunited"); unquoted, Snowflake would look for the
-- upper-case name KEVINBILLAUNITED and fail with "does not exist".
--
-- What it creates (least privilege, two roles):
--
--   THELOOK_WH            X-SMALL warehouse, suspends after 60 s idle
--   THELOOK_RM            resource monitor: hard stop at 10 credits/month
--   THELOOK               database
--   THELOOK.RAW           schema for raw theLook tables
--   THELOOK.RAW.LOAD_STAGE  internal stage for Parquet files
--
--   THELOOK_LOADER        role: may write RAW only (load script)
--   THELOOK_TRANSFORMER   role: reads RAW, builds dbt schemas (dbt)
--   THELOOK_SVC           service user (TYPE = SERVICE: key-pair only,
--                         no password, cannot use Snowsight). Used by
--                         dbt and the load script.
--
-- Your own user also gets both roles, so you can look at the data in
-- Snowsight without using ACCOUNTADMIN.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Cost guardrail (needs ACCOUNTADMIN)
-- ---------------------------------------------------------------------
use role accountadmin;

create resource monitor if not exists thelook_rm
    with credit_quota = 10
    frequency = monthly
    start_timestamp = immediately
    triggers
        on 75 percent do notify
        on 100 percent do suspend_immediate;

-- ---------------------------------------------------------------------
-- 2. Warehouse, database, schema, stage (owned by SYSADMIN)
-- ---------------------------------------------------------------------
use role sysadmin;

create warehouse if not exists thelook_wh
    warehouse_size = xsmall
    auto_suspend = 60                -- seconds idle before it stops billing
    auto_resume = true
    initially_suspended = true
    statement_timeout_in_seconds = 900
    comment = 'theLook dbt warehouse (portfolio project)';

create database if not exists thelook
    comment = 'theLook e-commerce warehouse (synthetic data)';

create schema if not exists thelook.raw
    comment = 'Raw theLook tables loaded from the BigQuery snapshot';

create stage if not exists thelook.raw.load_stage
    comment = 'Internal stage for Parquet files from scripts/snowflake/load_raw.py';

use role accountadmin;
alter warehouse thelook_wh set resource_monitor = thelook_rm;

-- ---------------------------------------------------------------------
-- 3. Roles (USERADMIN creates roles and users; SECURITYADMIN grants)
-- ---------------------------------------------------------------------
use role useradmin;

create role if not exists thelook_loader
    comment = 'Writes raw theLook tables in THELOOK.RAW';
create role if not exists thelook_transformer
    comment = 'Reads THELOOK.RAW, builds dbt schemas in THELOOK';

use role securityadmin;

-- Custom roles roll up to SYSADMIN (Snowflake best practice), so admins
-- keep control of everything these roles create.
grant role thelook_loader to role sysadmin;
grant role thelook_transformer to role sysadmin;

-- Loader: run the warehouse, write tables in RAW, use the stage.
grant usage on warehouse thelook_wh to role thelook_loader;
grant usage on database thelook to role thelook_loader;
grant usage on schema thelook.raw to role thelook_loader;
grant create table on schema thelook.raw to role thelook_loader;
grant read, write on stage thelook.raw.load_stage to role thelook_loader;

-- Transformer: run the warehouse, read RAW, create its own schemas.
grant usage on warehouse thelook_wh to role thelook_transformer;
grant usage on database thelook to role thelook_transformer;
grant create schema on database thelook to role thelook_transformer;
grant usage on schema thelook.raw to role thelook_transformer;
grant select on all tables in schema thelook.raw to role thelook_transformer;
grant select on future tables in schema thelook.raw to role thelook_transformer;

-- ---------------------------------------------------------------------
-- 4. Service user for dbt + scripts (key-pair only)
-- ---------------------------------------------------------------------
use role useradmin;

create user if not exists thelook_svc
    type = service
    default_role = thelook_transformer
    default_warehouse = thelook_wh
    default_namespace = thelook.raw
    comment = 'dbt + load script; key-pair authentication only';

use role securityadmin;

grant role thelook_loader to user thelook_svc;
grant role thelook_transformer to user thelook_svc;

-- Your own user, for browsing in Snowsight.  <-- change the user name
-- Exact (case-sensitive) output of select current_user(), in double quotes.
grant role thelook_loader to user "YOUR_SNOWSIGHT_USERNAME";
grant role thelook_transformer to user "YOUR_SNOWSIGHT_USERNAME";

-- ---------------------------------------------------------------------
-- 5. Check
-- ---------------------------------------------------------------------
show grants to role thelook_loader;
show grants to role thelook_transformer;
show grants to user thelook_svc;
