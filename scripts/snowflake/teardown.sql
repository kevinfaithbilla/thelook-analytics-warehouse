-- =====================================================================
-- Remove everything setup.sql created (e.g. when the trial ends).
-- Run in a Snowsight worksheet. Irreversible: drops the THELOOK database
-- (raw tables and every dbt schema) after Time Travel retention.
-- =====================================================================

use role securityadmin;
drop user if exists thelook_svc;
drop role if exists thelook_transformer;
drop role if exists thelook_loader;

use role sysadmin;
drop database if exists thelook;
drop warehouse if exists thelook_wh;

use role accountadmin;
drop resource monitor if exists thelook_rm;
