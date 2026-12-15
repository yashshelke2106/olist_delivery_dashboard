-- Recompute the new Overview insights in DuckDB, with the same rules as the Power BI model.
-- Run from the project root: uv run python src/check_totals.py sql/04_check_overview.sql

CREATE OR REPLACE TEMP TABLE reviews_latest AS
SELECT order_id, arg_max(review_score, review_answer_timestamp) AS review_score
FROM read_csv_auto('data/raw/olist_order_reviews_dataset.csv')
GROUP BY order_id;

CREATE OR REPLACE TEMP TABLE fo AS
WITH o AS (
    SELECT o.order_id, o.order_purchase_timestamp::DATE AS purchase_date,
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
SELECT o.order_id, o.purchase_date, o.is_valid_delivery,
       CASE WHEN o.is_valid_delivery THEN o.days_late_raw END     AS days_late,
       CASE WHEN o.is_valid_delivery THEN o.days_late_raw > 0 END AS is_late,
       r.review_score
FROM o LEFT JOIN reviews_latest r USING (order_id);

-- Review score by delivery timing (the Delivery Timing column, where days_late = delivered date minus estimated date)
SELECT CASE WHEN days_late <= -15 THEN '1 15+ days early'
            WHEN days_late <= -8  THEN '2 8-14 days early'
            WHEN days_late <= -1  THEN '3 1-7 days early'
            WHEN days_late = 0    THEN '4 On the due date'
            WHEN days_late <= 3   THEN '5 1-3 days late'
            WHEN days_late <= 7   THEN '6 4-7 days late'
            WHEN days_late <= 14  THEN '7 8-14 days late'
            ELSE '8 15+ days late' END                                      AS delivery_timing,
       count(*)                                                             AS delivered_orders,
       count(review_score)                                                  AS reviewed_orders,
       round(avg(review_score), 2)                                          AS avg_review,
       round(avg((review_score <= 2)::INT) FILTER (WHERE review_score IS NOT NULL), 3) AS low_review_pct
FROM fo
WHERE days_late IS NOT NULL
GROUP BY 1
ORDER BY 1;

-- Late rate and orders by purchase month (the two monthly charts)
SELECT strftime(purchase_date, '%Y-%m')                                      AS purchase_month,
       count(*)                                                             AS orders,
       count(*) FILTER (WHERE is_valid_delivery)                            AS delivered,
       count(*) FILTER (WHERE is_late)                                      AS late,
       round(count(*) FILTER (WHERE is_late) / count(*) FILTER (WHERE is_valid_delivery), 3) AS late_pct
FROM fo
GROUP BY 1
ORDER BY 1
