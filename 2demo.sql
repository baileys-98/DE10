SELECT dwh.load_incremental();

SELECT dq_id, checked_at, check_name, status, details
FROM dwh.dq_results
ORDER BY dq_id DESC
LIMIT 8;

SELECT source_table, last_updated_at
FROM dwh.etl_watermarks
ORDER BY source_table;
