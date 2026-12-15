-- Size the Recommendations page levers in DuckDB, with the same rules as the Power BI model.
-- Run from the project root: uv run python src/check_totals.py sql/06_check_recommendations.sql
-- Avoidable late orders = late orders above a stated benchmark rate. Extra 1-2 star reviews use the
-- low-review gap between late and on-time orders (association, not proof of cause). Levers overlap, so do not add them up.

CREATE OR REPLACE TEMP TABLE reviews_latest AS
SELECT order_id, arg_max(review_score, review_answer_timestamp) AS review_score
FROM read_csv_auto('data/raw/olist_order_reviews_dataset.csv')
GROUP BY order_id;

CREATE OR REPLACE TEMP TABLE fo AS
WITH o AS (
    SELECT o.*, c.customer_state,
           (o.order_status = 'delivered'
            AND o.order_delivered_customer_date IS NOT NULL
            AND o.order_delivered_customer_date >= o.order_purchase_timestamp
            AND (o.order_delivered_carrier_date IS NULL OR o.order_delivered_carrier_date >= o.order_purchase_timestamp)
           ) AS is_valid_delivery,
           date_diff('day', o.order_estimated_delivery_date::DATE, o.order_delivered_customer_date::DATE) AS days_late_raw
    FROM read_csv_auto('data/raw/olist_orders_dataset.csv') o
    JOIN read_csv_auto('data/raw/olist_customers_dataset.csv') c USING (customer_id)
    WHERE o.order_purchase_timestamp >= TIMESTAMP '2017-01-01'
      AND o.order_purchase_timestamp <  TIMESTAMP '2018-09-01'
)
SELECT o.order_id, o.customer_state, date_trunc('month', o.order_purchase_timestamp)::DATE AS purchase_month,
       o.order_delivered_carrier_date, o.is_valid_delivery,
       CASE WHEN o.is_valid_delivery THEN o.days_late_raw END     AS days_late,
       CASE WHEN o.is_valid_delivery THEN o.days_late_raw > 0 END AS is_late,
       CASE WHEN o.is_valid_delivery THEN date_diff('day', o.order_purchase_timestamp, o.order_delivered_customer_date) END AS delivery_days,
       CASE WHEN o.is_valid_delivery THEN date_diff('day', o.order_purchase_timestamp::DATE, o.order_estimated_delivery_date::DATE) END AS promised_days,
       CASE WHEN o.is_valid_delivery AND o.order_delivered_carrier_date IS NOT NULL
            THEN date_diff('day', o.order_delivered_carrier_date, o.order_delivered_customer_date) END AS transit_days,
       CASE WHEN o.is_valid_delivery AND o.order_delivered_carrier_date IS NOT NULL
            THEN date_diff('day', o.order_purchase_timestamp, o.order_delivered_carrier_date) END AS dispatch_days,
       r.review_score
FROM o LEFT JOIN reviews_latest r USING (order_id);

-- Benchmarks: marketplace late rate and the low-review (1-2 star) gap between late and on-time orders
CREATE OR REPLACE TEMP TABLE bench AS
SELECT avg(is_late::INT) FILTER (WHERE is_valid_delivery) AS late_rate,
       avg((review_score <= 2)::INT) FILTER (WHERE is_late AND review_score IS NOT NULL) AS low_late,
       avg((review_score <= 2)::INT) FILTER (WHERE is_valid_delivery AND NOT is_late AND review_score IS NOT NULL) AS low_on_time
FROM fo;

SELECT round(late_rate, 4) AS late_rate, round(low_late, 4) AS low_review_late, round(low_on_time, 4) AS low_review_on_time,
       round(low_late - low_on_time, 4) AS low_review_gap
FROM bench;

-- Lever 1, peak months: late rate and carrier transit by purchase month
SELECT strftime(purchase_month, '%Y-%m') AS month,
       count(*) FILTER (WHERE is_valid_delivery) AS delivered,
       count(*) FILTER (WHERE is_late)           AS late,
       round(avg(is_late::INT) FILTER (WHERE is_valid_delivery), 3) AS late_rate,
       round(avg(transit_days), 1)  AS avg_transit_days,
       round(avg(promised_days), 1) AS avg_promised_days
FROM fo GROUP BY 1 ORDER BY 1;

-- Lever 1 sizing: late orders above the marketplace rate in Nov 2017, Feb 2018 and Mar 2018
SELECT count(*) FILTER (WHERE is_valid_delivery) AS delivered,
       count(*) FILTER (WHERE is_late) AS late,
       round(count(*) FILTER (WHERE is_late) - count(*) FILTER (WHERE is_valid_delivery) * (SELECT late_rate FROM bench), 0) AS excess_late,
       round((count(*) FILTER (WHERE is_late) - count(*) FILTER (WHERE is_valid_delivery) * (SELECT late_rate FROM bench))
             * (SELECT low_late - low_on_time FROM bench), 0) AS extra_low_reviews,
       round(count(*) FILTER (WHERE is_late) / (SELECT count(*) FROM fo WHERE is_late), 3) AS share_of_all_late
FROM fo WHERE strftime(purchase_month, '%Y-%m') IN ('2017-11', '2018-02', '2018-03');

-- Lever 2, SP to RJ route (seller state to customer state, distinct orders as in the Routes page)
CREATE OR REPLACE TEMP TABLE route_orders AS
SELECT DISTINCT s.seller_state, fo.customer_state, fo.order_id, fo.is_valid_delivery, fo.is_late, fo.transit_days, fo.dispatch_days
FROM read_csv_auto('data/raw/olist_order_items_dataset.csv') i
JOIN fo USING (order_id)
JOIN read_csv_auto('data/raw/olist_sellers_dataset.csv') s USING (seller_id);

SELECT seller_state || ' to ' || customer_state AS route,
       count(*) FILTER (WHERE is_valid_delivery) AS delivered,
       count(*) FILTER (WHERE is_late) AS late,
       round(avg(is_late::INT) FILTER (WHERE is_valid_delivery), 3) AS late_rate,
       round(avg(dispatch_days), 2) AS avg_dispatch_days,
       round(avg(transit_days), 2) AS avg_transit_days,
       round(count(*) FILTER (WHERE is_late) - count(*) FILTER (WHERE is_valid_delivery) * (SELECT late_rate FROM bench), 0) AS excess_late,
       round((count(*) FILTER (WHERE is_late) - count(*) FILTER (WHERE is_valid_delivery) * (SELECT late_rate FROM bench))
             * (SELECT low_late - low_on_time FROM bench), 0) AS extra_low_reviews
FROM route_orders
WHERE (seller_state, customer_state) IN (('SP', 'RJ'), ('SP', 'SP'), ('SP', 'MG'))
GROUP BY 1 ORDER BY 1;

-- Lever 3, seller handoff deadline (calendar-day rule): late orders above what on-time handoffs would give
WITH lim AS (
    SELECT order_id, max(shipping_limit_date) AS shipping_limit
    FROM read_csv_auto('data/raw/olist_order_items_dataset.csv') GROUP BY order_id
), h AS (
    SELECT fo.is_late, fo.order_delivered_carrier_date::DATE > lim.shipping_limit::DATE AS late_handoff
    FROM fo JOIN lim USING (order_id)
    WHERE fo.transit_days IS NOT NULL
)
SELECT count(*) FILTER (WHERE late_handoff) AS late_handoff_orders,
       count(*) FILTER (WHERE late_handoff AND is_late) AS late_of_those,
       round(avg(is_late::INT) FILTER (WHERE late_handoff), 3)     AS late_rate_late_handoff,
       round(avg(is_late::INT) FILTER (WHERE NOT late_handoff), 3) AS late_rate_on_time_handoff,
       round(count(*) FILTER (WHERE late_handoff AND is_late)
             - count(*) FILTER (WHERE late_handoff) * avg(is_late::INT) FILTER (WHERE NOT late_handoff), 0) AS excess_late,
       round((count(*) FILTER (WHERE late_handoff AND is_late)
             - count(*) FILTER (WHERE late_handoff) * avg(is_late::INT) FILTER (WHERE NOT late_handoff))
             * (SELECT low_late - low_on_time FROM bench), 0) AS extra_low_reviews
FROM h;

-- Lever 4, promise calibration by customer state (top 6 states by delivered orders)
SELECT customer_state,
       count(*) FILTER (WHERE is_valid_delivery) AS delivered,
       round(avg(is_late::INT) FILTER (WHERE is_valid_delivery), 3) AS late_rate,
       round(avg(promised_days), 1) AS avg_promised_days,
       round(avg(delivery_days), 1) AS avg_delivery_days,
       round(quantile_cont(delivery_days, 0.9), 0) AS p90_delivery_days,
       round(avg(-days_late), 1) AS avg_buffer_days
FROM fo WHERE is_valid_delivery
GROUP BY 1 ORDER BY delivered DESC LIMIT 6
