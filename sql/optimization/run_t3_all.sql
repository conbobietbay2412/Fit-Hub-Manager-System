-- =============================================================================
-- FITLIFE HUB - TASK T3 - MASTER RUNNER (psql)
-- Cách chạy (DB đã dựng bằng docker compose, thư mục ./sql được mount vào /sql):
--   docker exec -it fitlife-pg psql -U postgres -d fitlife_hub -f /sql/optimization/run_t3_all.sql
-- Thứ tự bắt buộc: 09 -> 15 (sau bộ nền 01..07 của T1).
-- =============================================================================
\set ON_ERROR_STOP on
\timing on
\pset pager off

\echo '>>> [T3.1 - 1/7] 09 Chỉ mục Secondary / Partial / Covering...'
\ir 09_t3_indexes.sql

\echo '>>> [T3.1 - 2/7] 10 Audit dữ liệu + EXCLUDE GiST (R1, R2) + R6...'
\ir 10_t3_constraints_audit_and_gist.sql

\echo '>>> [T3.2 - 3/7] 11 Phân vùng RANGE CheckIn theo tháng...'
\ir 11_t3_partition_checkin.sql

\echo '>>> [T3.2 - 4/7] 12 Cột suy diễn + Trigger + Thủ tục giao tác...'
\ir 12_t3_derived_triggers_procs.sql

\echo '>>> [T3.2 - 5/7] 13 Materialized View KB5..KB8...'
\ir 13_t3_materialized_views.sql

\echo '>>> [T3.2 - 6/7] 14 View bảo mật + 5 Role...'
\ir 14_t3_views_and_roles.sql

\echo '>>> [T3.2 - 7/7] 15 Kiểm thử nghiệm thu...'
\ir 15_t3_verify_t3.sql

\echo '>>> T3 HOÀN TẤT. Chạy thêm sql/07_verify_integrity.sql để xác nhận 18 kiểm tra vẫn = 0.'
