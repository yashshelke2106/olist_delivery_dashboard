-- Recompute the Routes page in DuckDB, with the same rules as the Power BI model.
-- Run from the project root: uv run python src/check_totals.py sql/03_check_routes.sql

CREATE OR REPLACE TEMP TABLE fo AS
WITH o AS (
    SELECT o.order_id, o.customer_id,
           (o.order_status = 'delivered'
            AND o.order_delivered_customer_date IS NOT NULL
            AND o.order_delivered_customer_date >= o.order_purchase_timestamp
            AND (o.order_delivered_carrier_date IS NULL OR o.order_delivered_carrier_date >= o.order_purchase_timestamp)
           ) AS is_valid_delivery,
           date_diff('day', o.order_estimated_delivery_date::DATE, o.order_delivered_customer_date::DATE) AS days_late_raw
    FROM read_csv_auto('data/raw/olist_orders_dataset.csv') o
    WHERE o.order_purchase_timestamp >= TIMESTAMP '2017-01-01'
      AND o.order_purchase_timestamp <  TIMESTAMP '2018-09-01'
)
SELECT order_id, customer_id, is_valid_delivery,
       CASE WHEN is_valid_delivery THEN days_late_raw > 0 END AS is_late
FROM o;

-- One row per route and order, as DISTINCTCOUNT(order_id) sees it in the matrix
CREATE OR REPLACE TEMP TABLE route_orders AS
SELECT DISTINCT s.seller_state, c.customer_state, fo.order_id, fo.is_valid_delivery, fo.is_late
FROM read_csv_auto('data/raw/olist_order_items_dataset.csv') i
JOIN fo USING (order_id)
JOIN read_csv_auto('data/raw/olist_sellers_dataset.csv') s USING (seller_id)
JOIN read_csv_auto('data/raw/olist_customers_dataset.csv') c ON c.customer_id = fo.customer_id;

-- How many routes pass the 50-delivered-order bar, and how many delivered orders they cover
WITH r AS (
    SELECT seller_state, customer_state, count(*) FILTER (WHERE is_valid_delivery) AS delivered
    FROM route_orders GROUP BY ALL
)
SELECT count(*) AS routes_total,
       count(*) FILTER (WHERE delivered >= 50) AS routes_50plus,
       sum(delivered) FILTER (WHERE delivered >= 50) AS delivered_in_50plus_routes,
       sum(delivered) AS delivered_all_routes
FROM r;

-- Matrix cells: Route Late % (50+ orders), worst 10 routes
SELECT seller_state, customer_state,
       count(*) FILTER (WHERE is_valid_delivery) AS delivered,
       count(*) FILTER (WHERE is_late)           AS late,
       round(count(*) FILTER (WHERE is_late) / count(*) FILTER (WHERE is_valid_delivery), 3) AS late_pct
FROM route_orders
GROUP BY ALL
HAVING count(*) FILTER (WHERE is_valid_delivery) >= 50
ORDER BY late_pct DESC
LIMIT 10;

-- Column chart: Late Orders by customer state, order grain, top 5 and share of all late orders
WITH c AS (
    SELECT cu.customer_state,
           count(*) FILTER (WHERE fo.is_late)           AS late_orders,
           count(*) FILTER (WHERE fo.is_valid_delivery) AS delivered
    FROM fo JOIN read_csv_auto('data/raw/olist_customers_dataset.csv') cu USING (customer_id)
    GROUP BY ALL
)
SELECT customer_state, late_orders, delivered,
       round(late_orders / delivered, 3)              AS late_pct,
       round(late_orders / sum(late_orders) OVER (), 3) AS share_of_late_orders
FROM c
ORDER BY late_orders DESC
LIMIT 5
;

-- Page headline: routes with the most late orders, and late orders above the marketplace rate (6,529 / 96,038)
WITH m AS (
    SELECT count(*) FILTER (WHERE is_late) / count(*) FILTER (WHERE is_valid_delivery) AS rate FROM fo
),
r AS (
    SELECT seller_state, customer_state,
           count(*) FILTER (WHERE is_valid_delivery) AS delivered,
           count(*) FILTER (WHERE is_late)           AS late
    FROM route_orders GROUP BY ALL
)
SELECT seller_state, customer_state, delivered, late,
       round(late / delivered, 3)          AS late_pct,
       round(late - delivered * m.rate, 0) AS late_above_marketplace_rate
FROM r, m
ORDER BY late DESC
LIMIT 5
