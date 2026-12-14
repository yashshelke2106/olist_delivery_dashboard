-- Recompute the dashboard's headline numbers in DuckDB, with the same rules as the Power Query steps.
-- The dashboard is right only if its cards match these outputs.
-- Run from the project root: uv run python src/check_totals.py

CREATE OR REPLACE TEMP TABLE reviews_latest AS
SELECT order_id, arg_max(review_score, review_answer_timestamp) AS review_score
FROM read_csv_auto('data/raw/olist_order_reviews_dataset.csv')
GROUP BY order_id;

CREATE OR REPLACE TEMP TABLE fact_orders AS
SELECT o.order_id, o.customer_id, o.order_status,
       o.order_purchase_timestamp::DATE AS purchase_date,
       (o.order_status = 'delivered'
        AND o.order_delivered_customer_date IS NOT NULL
        AND o.order_delivered_customer_date >= o.order_purchase_timestamp
        AND (o.order_delivered_carrier_date IS NULL OR o.order_delivered_carrier_date >= o.order_purchase_timestamp)
       ) AS is_valid_delivery,
       date_diff('day', o.order_purchase_timestamp::DATE, o.order_delivered_customer_date::DATE) AS delivery_days_raw,
       date_diff('day', o.order_estimated_delivery_date::DATE, o.order_delivered_customer_date::DATE) AS days_late_raw,
       r.review_score
FROM read_csv_auto('data/raw/olist_orders_dataset.csv') o
LEFT JOIN reviews_latest r USING (order_id)
WHERE o.order_purchase_timestamp >= TIMESTAMP '2017-01-01'
  AND o.order_purchase_timestamp <  TIMESTAMP '2018-09-01';

CREATE OR REPLACE TEMP TABLE fact_orders_final AS
SELECT *,
       CASE WHEN is_valid_delivery THEN delivery_days_raw END AS delivery_days,
       CASE WHEN is_valid_delivery THEN days_late_raw END     AS days_late,
       CASE WHEN is_valid_delivery THEN days_late_raw > 0 END AS is_late
FROM fact_orders;

-- Overview cards
SELECT count(*)                                                    AS orders,
       count(*) FILTER (WHERE is_valid_delivery)                   AS delivered_orders,
       count(*) FILTER (WHERE is_late)                             AS late_orders,
       round(count(*) FILTER (WHERE is_late) / count(*) FILTER (WHERE is_valid_delivery), 4) AS late_pct,
       round(avg(delivery_days), 2)                                AS avg_delivery_days,
       round(-avg(days_late), 2)                                   AS promise_buffer_days,
       round(avg(review_score) FILTER (WHERE is_late = false), 2)  AS avg_review_on_time,
       round(avg(review_score) FILTER (WHERE is_late), 2)          AS avg_review_late
FROM fact_orders_final;

-- Low-review share by lateness, and the extra 1-2 star reviews associated with lateness
WITH s AS (
    SELECT is_late,
           count(*) AS orders,
           avg((review_score <= 2)::INT) FILTER (WHERE review_score IS NOT NULL) AS low_review_pct
    FROM fact_orders_final WHERE is_late IS NOT NULL GROUP BY is_late
)
SELECT round(max(low_review_pct) FILTER (WHERE is_late), 4)     AS low_review_pct_late,
       round(max(low_review_pct) FILTER (WHERE NOT is_late), 4) AS low_review_pct_on_time,
       round(max(orders) FILTER (WHERE is_late)
             * (max(low_review_pct) FILTER (WHERE is_late) - max(low_review_pct) FILTER (WHERE NOT is_late)), 0)
             AS extra_low_reviews_from_lateness
FROM s;

-- Item-level totals
SELECT round(sum(i.price), 2) AS gmv, round(sum(i.freight_value), 2) AS freight,
       round(sum(i.freight_value) / sum(i.price), 4) AS freight_pct
FROM read_csv_auto('data/raw/olist_order_items_dataset.csv') i
JOIN fact_orders_final f USING (order_id);

-- Top 10 sellers by excess late orders (min 30 delivered orders)
WITH si AS (
    SELECT DISTINCT i.seller_id, f.order_id, f.is_valid_delivery, f.is_late
    FROM read_csv_auto('data/raw/olist_order_items_dataset.csv') i
    JOIN fact_orders_final f USING (order_id)
),
s AS (
    SELECT seller_id,
           count(*) FILTER (WHERE is_valid_delivery) AS delivered,
           count(*) FILTER (WHERE is_late)           AS late
    FROM si GROUP BY seller_id
),
-- marketplace late rate over distinct orders, as ALL(dim_seller) gives in DAX
m AS (SELECT count(*) FILTER (WHERE is_late) / count(*) FILTER (WHERE is_valid_delivery) AS rate FROM fact_orders_final)
SELECT seller_id, delivered, late, round(late / delivered, 4) AS late_pct,
       round(late - delivered * m.rate, 1) AS excess_late_orders
FROM s, m
WHERE delivered >= 30
ORDER BY excess_late_orders DESC
LIMIT 10;
