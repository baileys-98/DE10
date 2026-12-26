WITH chosen AS (
    SELECT customer_id
    FROM dwh.dim_customer
    GROUP BY customer_id
    ORDER BY COUNT(*) DESC, customer_id
    LIMIT 1
)
SELECT
    d.customer_id,
    d.name,
    d.city,
    d.address,
    d.valid_from,
    d.valid_to,
    d.is_current
FROM dwh.dim_customer d
JOIN chosen c ON c.customer_id = d.customer_id
ORDER BY d.valid_from;


WITH chosen AS (
    SELECT product_id
    FROM dwh.dim_product
    GROUP BY product_id
    ORDER BY COUNT(*) DESC, product_id
    LIMIT 1
)
SELECT
    d.product_id,
    d.name,
    d.category,
    d.price,
    d.valid_from,
    d.valid_to,
    d.is_current
FROM dwh.dim_product d
JOIN chosen c ON c.product_id = d.product_id
ORDER BY d.valid_from;

WITH revenue_at_order AS (
    SELECT
        c.city,
        SUM(f.qty * f.price) AS revenue
    FROM dwh.fact_order_items f
    JOIN dwh.dim_customer c ON c.customer_sk = f.customer_sk
    GROUP BY c.city
),
revenue_current AS (
    SELECT
        COALESCE(current_c.city, '[клиент удалён]') AS city,
        SUM(f.qty * f.price) AS revenue
    FROM dwh.fact_order_items f
    JOIN dwh.dim_customer order_c ON order_c.customer_sk = f.customer_sk
    LEFT JOIN dwh.dim_customer current_c
      ON current_c.customer_id = order_c.customer_id
     AND current_c.is_current = TRUE
    GROUP BY COALESCE(current_c.city, '[клиент удалён]')
)
SELECT
    COALESCE(a.city, c.city) AS city,
    ROUND(COALESCE(a.revenue, 0), 2) AS revenue_by_city_at_order,
    ROUND(COALESCE(c.revenue, 0), 2) AS revenue_by_current_city,
    ROUND(COALESCE(c.revenue, 0) - COALESCE(a.revenue, 0), 2) AS difference
FROM revenue_at_order a
FULL OUTER JOIN revenue_current c ON c.city = a.city
ORDER BY city;

SELECT
    (SELECT COUNT(*) FROM oltp.customers WHERE is_deleted = FALSE) AS oltp_active_customers,
    (SELECT COUNT(*) FROM dwh.dim_customer WHERE is_current = TRUE) AS dwh_current_customers,
    (SELECT COUNT(*) FROM oltp.products WHERE is_deleted = FALSE) AS oltp_active_products,
    (SELECT COUNT(*) FROM dwh.dim_product WHERE is_current = TRUE) AS dwh_current_products;

DROP TABLE IF EXISTS pg_temp.de10_repeat_before;

CREATE TEMP TABLE de10_repeat_before
ON COMMIT PRESERVE ROWS
AS
SELECT
    (SELECT COUNT(*) FROM dwh.dim_customer) AS customer_versions,
    (SELECT COUNT(*) FROM dwh.dim_product) AS product_versions,
    (SELECT COUNT(*) FROM dwh.fact_order_items) AS facts,
    (SELECT COUNT(*) FROM dwh.stg_customers) AS stg_customers,
    (SELECT COUNT(*) FROM dwh.stg_products) AS stg_products,
    (SELECT COUNT(*) FROM dwh.stg_orders) AS stg_orders,
    (SELECT COUNT(*) FROM dwh.stg_order_items) AS stg_order_items,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.customer_sk), ''))
     FROM dwh.dim_customer x) AS customer_hash,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.product_sk), ''))
     FROM dwh.dim_product x) AS product_hash,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.fact_sk), ''))
     FROM dwh.fact_order_items x) AS fact_hash,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), ''))
     FROM dwh.stg_customers x) AS stg_customers_hash,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), ''))
     FROM dwh.stg_products x) AS stg_products_hash,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), ''))
     FROM dwh.stg_orders x) AS stg_orders_hash,
    (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.order_id, x.product_id), ''))
     FROM dwh.stg_order_items x) AS stg_order_items_hash,
    (SELECT jsonb_object_agg(source_table, last_updated_at)
     FROM dwh.etl_watermarks) AS watermarks;

SELECT dwh.load_incremental();

SELECT
    b.customer_versions AS customer_versions_before,
    (SELECT COUNT(*) FROM dwh.dim_customer) AS customer_versions_after,
    (SELECT COUNT(*) FROM dwh.dim_customer) - b.customer_versions AS customer_versions_delta,
    b.product_versions AS product_versions_before,
    (SELECT COUNT(*) FROM dwh.dim_product) AS product_versions_after,
    (SELECT COUNT(*) FROM dwh.dim_product) - b.product_versions AS product_versions_delta,
    b.facts AS facts_before,
    (SELECT COUNT(*) FROM dwh.fact_order_items) AS facts_after,
    (SELECT COUNT(*) FROM dwh.fact_order_items) - b.facts AS facts_delta,
    b.stg_customers = (SELECT COUNT(*) FROM dwh.stg_customers)
      AND b.stg_products = (SELECT COUNT(*) FROM dwh.stg_products)
      AND b.stg_orders = (SELECT COUNT(*) FROM dwh.stg_orders)
      AND b.stg_order_items = (SELECT COUNT(*) FROM dwh.stg_order_items)
      AND b.stg_customers_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), '')) FROM dwh.stg_customers x)
      AND b.stg_products_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), '')) FROM dwh.stg_products x)
      AND b.stg_orders_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), '')) FROM dwh.stg_orders x)
      AND b.stg_order_items_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.order_id, x.product_id), '')) FROM dwh.stg_order_items x)
      AS staging_unchanged,
    b.customer_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.customer_sk), '')) FROM dwh.dim_customer x)
      AND b.product_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.product_sk), '')) FROM dwh.dim_product x)
      AND b.fact_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.fact_sk), '')) FROM dwh.fact_order_items x)
      AS dwh_data_unchanged,
    b.watermarks = (SELECT jsonb_object_agg(source_table, last_updated_at)
                    FROM dwh.etl_watermarks) AS watermarks_unchanged,
    CASE
      WHEN b.customer_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.customer_sk), '')) FROM dwh.dim_customer x)
       AND b.product_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.product_sk), '')) FROM dwh.dim_product x)
       AND b.fact_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.fact_sk), '')) FROM dwh.fact_order_items x)
       AND b.stg_customers_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), '')) FROM dwh.stg_customers x)
       AND b.stg_products_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), '')) FROM dwh.stg_products x)
       AND b.stg_orders_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.id), '')) FROM dwh.stg_orders x)
       AND b.stg_order_items_hash = (SELECT md5(COALESCE(string_agg(md5(to_jsonb(x)::TEXT), '' ORDER BY x.order_id, x.product_id), '')) FROM dwh.stg_order_items x)
       AND b.watermarks = (SELECT jsonb_object_agg(source_table, last_updated_at)
                           FROM dwh.etl_watermarks)
      THEN 'PASS' ELSE 'FAIL'
    END AS idempotency_check
FROM de10_repeat_before b;

SELECT dq_id, checked_at, check_name, status, details
FROM dwh.dq_results
ORDER BY dq_id;

SELECT status, COUNT(*) AS checks_count
FROM dwh.dq_results
GROUP BY status
ORDER BY status;
