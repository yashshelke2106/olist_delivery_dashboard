-- Profile the raw Olist CSVs before deciding any cleaning rule.
-- Run the queries one by one in a notebook or the DuckDB CLI from the project root.

CREATE OR REPLACE VIEW orders  AS SELECT * FROM read_csv_auto('data/raw/olist_orders_dataset.csv');
CREATE OR REPLACE VIEW items   AS SELECT * FROM read_csv_auto('data/raw/olist_order_items_dataset.csv');
CREATE OR REPLACE VIEW reviews AS SELECT * FROM read_csv_auto('data/raw/olist_order_reviews_dataset.csv');
CREATE OR REPLACE VIEW products AS SELECT * FROM read_csv_auto('data/raw/olist_products_dataset.csv');
CREATE OR REPLACE VIEW translation AS SELECT * FROM read_csv_auto('data/raw/product_category_name_translation.csv');

-- orders by status, and how many have an actual delivery date
SELECT order_status, count(*) AS orders, count(order_delivered_customer_date) AS has_delivered_date
FROM orders GROUP BY 1 ORDER BY 2 DESC;

-- orders per month (2016 and Sep-Oct 2018 are nearly empty)
SELECT strftime(order_purchase_timestamp, '%Y-%m') AS month, count(*) AS orders
FROM orders GROUP BY 1 ORDER BY 1;

-- late rate on delivered orders: delivered after the estimated date (by calendar day)
SELECT count(*) AS delivered_with_date,
       round(avg((order_delivered_customer_date::DATE > order_estimated_delivery_date::DATE)::INT), 4) AS late_rate
FROM orders WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL;

-- items: several rows per order; orders with more than one seller
SELECT count(*) AS item_rows, count(DISTINCT order_id) AS orders_with_items,
       (SELECT count(*) FROM (SELECT order_id FROM items GROUP BY 1 HAVING count(DISTINCT seller_id) > 1)) AS multi_seller_orders
FROM items;

-- reviews: orders with 2+ reviews, review ids reused across orders
SELECT count(*) AS reviews,
       (SELECT count(*) FROM (SELECT order_id FROM reviews GROUP BY 1 HAVING count(*) > 1))                  AS orders_with_2plus_reviews,
       (SELECT count(*) FROM (SELECT review_id FROM reviews GROUP BY 1 HAVING count(DISTINCT order_id) > 1)) AS review_ids_on_2plus_orders
FROM reviews;

-- categories with no English name
SELECT DISTINCT product_category_name FROM products
WHERE product_category_name IS NOT NULL
  AND product_category_name NOT IN (SELECT product_category_name FROM translation);

-- impossible timestamps
SELECT count(*) AS orders_with_dates_before_purchase FROM orders
WHERE order_delivered_customer_date < order_purchase_timestamp OR order_delivered_carrier_date < order_purchase_timestamp;
