-- Recompute the Sellers page in DuckDB, with the same rules as the Power BI model.
-- Run from the project root: uv run python src/check_totals.py sql/05_check_sellers.sql

CREATE OR REPLACE TEMP TABLE reviews_latest AS
SELECT order_id, arg_max(review_score, review_answer_timestamp) AS review_score
FROM read_csv_auto('data/raw/olist_order_reviews_dataset.csv')
GROUP BY order_id;

-- Dispatch Days and Transit Days follow the fact_orders calculated columns:
-- DATEDIFF in days, only for valid deliveries that have a carrier handoff date
CREATE OR REPLACE TEMP TABLE fo AS
WITH o AS (
    SELECT o.order_id, o.order_purchase_timestamp, o.order_delivered_carrier_date, o.order_delivered_customer_date,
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
SELECT o.order_id, o.order_delivered_carrier_date, o.is_valid_delivery,
       CASE WHEN o.is_valid_delivery THEN o.days_late_raw > 0 END AS is_late,
       CASE WHEN o.is_valid_delivery AND o.order_delivered_carrier_date IS NOT NULL
            THEN date_diff('day', o.order_purchase_timestamp, o.order_delivered_carrier_date) END AS dispatch_days,
       CASE WHEN o.is_valid_delivery AND o.order_delivered_carrier_date IS NOT NULL
            THEN date_diff('day', o.order_delivered_carrier_date, o.order_delivered_customer_date) END AS transit_days,
       r.review_score
FROM o LEFT JOIN reviews_latest r USING (order_id);

-- Cards and bar chart: average dispatch and transit days, overall and by delivery status
SELECT 'All delivered' AS delivery_status, count(dispatch_days) AS orders,
       round(avg(dispatch_days), 2) AS avg_dispatch_days, round(avg(transit_days), 2) AS avg_transit_days,
       round(avg(dispatch_days) + avg(transit_days), 2) AS avg_total_days
FROM fo
UNION ALL
SELECT CASE WHEN is_late THEN 'Late' ELSE 'On time' END, count(dispatch_days),
       round(avg(dispatch_days), 2), round(avg(transit_days), 2),
       round(avg(dispatch_days) + avg(transit_days), 2)
FROM fo WHERE is_valid_delivery
GROUP BY 1
ORDER BY 1;

-- One row per seller and order, as DISTINCTCOUNT(order_id) sees fact_order_items
CREATE OR REPLACE TEMP TABLE seller_orders AS
SELECT DISTINCT i.seller_id, s.seller_state, fo.order_id, fo.is_valid_delivery, fo.is_late,
       fo.dispatch_days, fo.review_score
FROM read_csv_auto('data/raw/olist_order_items_dataset.csv') i
JOIN fo USING (order_id)
JOIN read_csv_auto('data/raw/olist_sellers_dataset.csv') s USING (seller_id);

-- Marketplace rate for Excess Late Orders: Seller Late % with ALL ( dim_seller )
CREATE OR REPLACE TEMP TABLE par AS
SELECT count(DISTINCT order_id) FILTER (WHERE is_late)
     / count(DISTINCT order_id) FILTER (WHERE is_valid_delivery) AS late_rate
FROM seller_orders;

CREATE OR REPLACE TEMP TABLE sellers AS
SELECT seller_id, any_value(seller_state) AS seller_state,
       count(*) FILTER (WHERE is_valid_delivery) AS delivered,
       count(*) FILTER (WHERE is_late)           AS late,
       count(*) FILTER (WHERE is_late) / nullif(count(*) FILTER (WHERE is_valid_delivery), 0) AS late_pct,
       avg(review_score)  AS avg_review,
       avg(dispatch_days) AS avg_dispatch
FROM seller_orders
GROUP BY seller_id;

-- Seller Code (dim_seller) = first 8 characters of seller_id. It must stay unique, or the scorecard would merge sellers.
SELECT count(*) AS sellers, count(DISTINCT seller_id) AS ids, count(DISTINCT left(seller_id, 8)) AS distinct_codes
FROM read_csv_auto('data/raw/olist_sellers_dataset.csv');

-- Seller scorecard: how many sellers pass the 50-order bar, and the top 5 by late orders above par
SELECT round((SELECT late_rate FROM par), 4) AS marketplace_late_rate,
       count(*) AS sellers_all,
       count(*) FILTER (WHERE delivered >= 50) AS sellers_50plus
FROM sellers;

SELECT s.seller_id, s.seller_state, s.delivered, s.late, round(s.late_pct, 4) AS late_pct,
       round(s.avg_dispatch, 1) AS dispatch_days, round(s.avg_review, 2) AS avg_review,
       round(s.late - s.delivered * p.late_rate, 2) AS excess_late
FROM sellers s, par p
WHERE s.delivered >= 50
ORDER BY excess_late DESC
LIMIT 5;

-- Scatter: seller late rate vs seller average review, sellers with 50+ delivered orders
SELECT count(*) AS sellers, round(corr(late_pct, avg_review), 3) AS r_late_vs_review
FROM sellers WHERE delivered >= 50;

SELECT CASE WHEN late_pct < 0.05 THEN '1 under 5%'
            WHEN late_pct < 0.10 THEN '2 5 to 10%'
            WHEN late_pct < 0.15 THEN '3 10 to 15%'
            ELSE '4 15% and up' END AS late_band,
       count(*) AS sellers,
       round(avg(avg_review), 2)    AS mean_seller_review,
       round(median(avg_review), 2) AS median_seller_review
FROM sellers WHERE delivered >= 50
GROUP BY 1 ORDER BY 1;

-- Seller handoff (not in the Power BI model): orders handed to the carrier after the shipping limit date.
-- Uses the latest item shipping_limit_date per order. The timestamp rule compares exact times (the literal deadline).
-- The calendar-day rule counts a handoff on the deadline day as on time, so it flags fewer orders.
WITH lim AS (
    SELECT order_id, max(shipping_limit_date) AS shipping_limit
    FROM read_csv_auto('data/raw/olist_order_items_dataset.csv')
    GROUP BY order_id
), h AS (
    SELECT fo.order_id, fo.is_late,
           fo.order_delivered_carrier_date > lim.shipping_limit             AS handoff_late_ts,
           fo.order_delivered_carrier_date::DATE > lim.shipping_limit::DATE AS handoff_late_day
    FROM fo JOIN lim USING (order_id)
    WHERE fo.dispatch_days IS NOT NULL
), t AS (
    SELECT 'timestamp' AS rule, is_late, handoff_late_ts AS late_handoff FROM h
    UNION ALL
    SELECT 'calendar day', is_late, handoff_late_day FROM h
)
SELECT rule, count(*) AS orders,
       round(avg(late_handoff::INT), 3) AS handoff_late_share,
       round(avg(is_late::INT) FILTER (WHERE late_handoff), 3)     AS late_rate_handoff_late,
       round(avg(is_late::INT) FILTER (WHERE NOT late_handoff), 3) AS late_rate_handoff_on_time,
       count(*) FILTER (WHERE is_late AND late_handoff) AS late_orders_handoff_late,
       count(*) FILTER (WHERE is_late)                  AS late_orders
FROM t
GROUP BY rule
ORDER BY rule DESC
