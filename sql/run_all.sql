-- =============================================================================
-- FITLIFE HUB - MASTER RUNNER SCRIPT (psql)
-- Cách chạy:
--   psql -U postgres -d fitlife_hub -f sql/run_all.sql
-- =============================================================================
\set ON_ERROR_STOP on
\timing on

\echo '>>> [1/7] Creating 35 normalized tables (DAG order, no circular FKs)...'
\ir 01_create_schema.sql

\echo '>>> [2/7] Seeding master data & staff transfer history...'
\ir 02_seed_master_data.sql

\echo '>>> [3/7] Seeding inventory, batches, transfers & active selling batches...'
\ir 03_seed_inventory.sql

\echo '>>> [4/7] Seeding members (40k), invoices (100k), payments & purchased packages...'
\ir 04_seed_members_sales.sql

\echo '>>> [5/7] Seeding classes, PT appointments (80k), ratings & commissions...'
\ir 05_seed_classes_pt.sql

\echo '>>> [6/7] Seeding check-ins (500k) & service usage logs (600k)...'
\ir 06_seed_checkin_usage.sql

\echo '>>> [7/7] Verifying row counts & cross-table referential integrity...'
\ir 07_verify_integrity.sql

\echo '>>> ALL DONE!'
