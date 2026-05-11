-- ============================================
-- PROJECT: ECOMMERCE FUNNEL & REVENUE ANALYSIS
-- PURPOSE: EDA, CLEANING, ANALYSIS, PREPARING
-- ============================================


------------------------------------
-- 01. UNDERSTANDING THE DATASET ---
------------------------------------
-- number of rows --
SELECT COUNT(*)
FROM ecommerce_funnel.events;

-- number of users -- 
SELECT COUNT(DISTINCT user_id)
FROM ecommerce_funnel.events
LIMIT 1;

-- distinct event_types --
SELECT DISTINCT event_type
FROM ecommerce_funnel.events
LIMIT 10;

-- event_type distribution --
SELECT event_type,
       event_count,
       event_count / SUM(event_count) OVER() AS pct_events
FROM (SELECT event_type,
       COUNT(*) AS event_count
      FROM ecommerce_funnel.events 
      GROUP BY event_type); 

-- timeframe --
SELECT MIN(event_time) AS first_event,
       MAX(event_time) AS last_event
FROM ecommerce_funnel.events;

-----------------------------
-- 02. CLEANING THE DATA ----
-----------------------------

-- checking for data quality --
SELECT COUNT(*)  -- how many sessions have purchases without views?
FROM (
SELECT 
    user_session,
    MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
    MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
    MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase
FROM ecommerce_funnel.events_clean
GROUP BY user_session
HAVING 
    MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) = 1
    AND MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) = 0
)

SELECT COUNT(*)
FROM (
      SELECT user_session
      FROM ecommerce_funnel.events_clean
      GROUP BY user_session
)

-- How many NULLs --
SELECT
      COUNTIF(user_id IS NULL) AS null_users,
      COUNTIF(event_type IS NULL) AS null_events,
      COUNTIF(event_time IS NULL) AS null_event_time
FROM ecommerce_funnel.events;

-- any value outliers --
SELECT DISTINCT event_type
FROM ecommerce_funnel.events;

SELECT COUNT(DISTINCT brand)  -- leave nulls for supporting columns as it doesn't affect analysis significantly
FROM ecommerce_funnel.events;

-- Deduplicate --
-- how many rows with duplicates -- 
SELECT COUNT(*) AS num_duplicate_rows
FROM (
SELECT *,
       COUNT(*) AS cnt
FROM ecommerce_funnel.events
GROUP BY ALL
HAVING COUNT(*) > 1
)

-- remove duplicates --
SELECT *
FROM (
  SELECT *,
         ROW_NUMBER() OVER(PARTITION BY user_id, event_type, product_id, event_time ORDER BY event_time) AS rn
  FROM ecommerce_funnel.events
) 
WHERE rn = 1;

-- CREATE CLEAN TABLE --
CREATE OR REPLACE TABLE ecommerce_funnel.events_clean AS 
SELECT event_time,
       LOWER(event_type) AS event_type,
       product_id,
       category_id,
       category_code,
       brand,
       price,
       user_id,
       user_session
FROM (
  SELECT *,
         ROW_NUMBER() OVER(PARTITION BY user_id, event_type, product_id, event_time ORDER BY event_time) AS rn
  FROM ecommerce_funnel.events
)
WHERE rn = 1;

-- VALIDATE NEW CLEAN TABLE --
-- looking to see new row count after getting rid of duplicates --
SELECT COUNT(*) AS num_duplicate_rows
FROM (
SELECT *,
       COUNT(*) AS cnt
FROM ecommerce_funnel.events_clean
GROUP BY ALL
HAVING COUNT(*) > 1
)

-------------------------
-- 03. DATA ANALYSIS ----
-------------------------

-- a. CONVERSION RATES --

WITH session_funnel AS (
SELECT
      user_session,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL
GROUP BY user_session
)

SELECT
      COUNT(*) AS total_sessions,
      SUM(viewed) AS viewed_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SUM(carted) / SUM(viewed) AS view_to_cart,
      SUM(purchased) / SUM(carted) AS cart_to_purchase,
      SUM(purchased) / SUM(viewed) AS view_to_purchase
FROM session_funnel;


-- b. DROP-OFF RATES -- 
-- This is just 1 - conversion rates --

-- c. Average Order Value --
SELECT 
      ROUND(SUM(session_revenue) / COUNT(*), 2) AS average_order_value
FROM(
SELECT 
    user_session,
    SUM(price) AS session_revenue
FROM ecommerce_funnel.events_clean 
WHERE event_type = 'purchase' AND user_session IS NOT NULL
GROUP BY user_session
);

-- average number of purchases --
SELECT AVG(purchase_per_session) AS avg_number_purchases
FROM (
SELECT 
    user_session,
    COUNT(*) AS purchase_per_session
FROM ecommerce_funnel.events_clean 
WHERE event_type = 'purchase' AND user_session IS NOT NULL
GROUP BY user_session
);

-- repeat customers --
-- all repeat customers --
SELECT COUNT(*) AS count_repeat_customers
FROM (
SELECT user_id, COUNT(user_session) AS number_of_sessions
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase'
GROUP BY user_id
HAVING COUNT(user_session) > 1
);

-- all repeat purchase customers --
SELECT COUNT(*) AS count_repeat_purchases
FROM (
SELECT user_id, COUNT(user_session) AS number_of_sessions
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase'
GROUP BY user_id
HAVING COUNT(user_session) > 1
);

-- repeat purchase rate --
WITH user_orders AS (
SELECT user_id,
       COUNT(DISTINCT user_session) AS order_count
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase' AND user_session IS NOT NULL
GROUP BY user_id
)

SELECT COUNTIF(order_count > 1) AS repeat_users,
       COUNT(*) AS total_users, 
       ROUND(COUNTIF(order_count > 1) / COUNT(*), 4) AS repeat_purchase_rate
FROM user_orders;

-- conversion winners & losers --
-- top categories --
SELECT category_code, COUNT(*) AS popular_categories
FROM ecommerce_funnel.events_clean
WHERE category_code IS NOT NULL
GROUP BY category_code
ORDER BY popular_categories DESC
LIMIT 10;

-- top purchased categories --
SELECT category_code, COUNT(*) AS popular_purchased_categories
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase' AND category_code IS NOT NULL
GROUP BY category_code
ORDER BY popular_purchased_categories DESC
LIMIT 10;

-- top categories (general) --
SELECT general_category, COUNT(*) AS popular_categories
FROM (
SELECT *,
       SPLIT(category_code, '.')[OFFSET(0)] AS general_category
FROM ecommerce_funnel.events_clean
)
WHERE category_code IS NOT NULL
GROUP BY general_category
ORDER BY popular_categories DESC
LIMIT 10;

SELECT general_category, COUNT(*) AS popular_categories
FROM (
SELECT *,
       ARRAY_SLICE(SPLIT(category_code, '.'),0,1) AS general_category
FROM ecommerce_funnel.events_clean
)
WHERE category_code IS NOT NULL 
GROUP BY general_category
ORDER BY popular_categories DESC
LIMIT 10;

-- top products -- 
SELECT product_id, COUNT(*) AS popular_products
FROM ecommerce_funnel.events_clean
GROUP BY product_id
ORDER BY popular_products DESC
LIMIT 10

-- top purchased products -- 
SELECT product_id, COUNT(*) AS popular_products
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase'
GROUP BY product_id
ORDER BY popular_products DESC
LIMIT 10

-- top brands --
SELECT brand, COUNT(*) AS popular_brands
FROM ecommerce_funnel.events_clean
WHERE brand IS NOT NULL
GROUP BY brand
ORDER BY popular_brands DESC
LIMIT 10

-- top purchased brands --
SELECT brand, COUNT(*) AS popular_brands
FROM ecommerce_funnel.events_clean
WHERE brand IS NOT NULL AND event_type = 'purchase'
GROUP BY brand
ORDER BY popular_brands DESC
LIMIT 10


-- bottom categories -- 
SELECT general_category, COUNT(*) AS unpopular_categories
FROM (
SELECT *,
       ARRAY_SLICE(SPLIT(category_code, '.'),0,1) AS general_category
FROM ecommerce_funnel.events_clean
)
WHERE category_code IS NOT NULL 
GROUP BY general_category
ORDER BY unpopular_categories ASC
LIMIT 10;

-- categories by conversion rate --
-- build flags -- 
WITH session_funnel AS (
SELECT
      user_session,
      SPLIT(category_code, '.')[OFFSET(0)] AS general_category,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL 
GROUP BY user_session, general_category
)

-- general categories --
SELECT
      general_category,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel
WHERE general_category IS NOT NULL
GROUP BY session_funnel.general_category
ORDER BY view_to_cart_rate DESC
LIMIT 20

-- look at the worst categories by view to cart, in detailed category classification
WITH session_funnel AS (
SELECT
      user_session,
      category_code,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL AND SPLIT(category_code, '.')[OFFSET(0)] IN ('apparel', 'country_yard', 'kids', 'medicine', 'appliances')
GROUP BY user_session, category_code
)

SELECT
      category_code,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel
WHERE category_code IS NOT NULL
GROUP BY session_funnel.category_code
ORDER BY view_to_cart_rate ASC
LIMIT 20

-- look at the most view categories among broad categories --
WITH session_funnel AS (
SELECT
      user_session,
      SPLIT(category_code, '.')[OFFSET(0)] AS general_category,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL 
GROUP BY user_session, general_category
)

SELECT
      general_category,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel
WHERE general_category IS NOT NULL
GROUP BY session_funnel.general_category
ORDER BY view_sessions DESC
LIMIT 20

-- BRAND BY CONVERSION RATES --
WITH session_funnel AS (
SELECT
      user_session,
      brand,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL 
GROUP BY user_session, brand
)

SELECT
      brand,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel
WHERE brand IS NOT NULL 
GROUP BY session_funnel.brand
ORDER BY view_to_cart_rate ASC
LIMIT 100

-- more than 500 views
WITH session_funnel AS (
SELECT
      user_session,
      brand,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL 
GROUP BY user_session, brand
)

SELECT
      brand,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel
WHERE brand IS NOT NULL 
GROUP BY session_funnel.brand
HAVING SUM(viewed) > 500
ORDER BY view_to_cart_rate ASC
LIMIT 100

-- more than 1000 views --
WITH session_funnel AS (
SELECT
      user_session,
      brand,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL 
GROUP BY user_session, brand
)

SELECT
      brand,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel
WHERE brand IS NOT NULL 
GROUP BY session_funnel.brand
HAVING SUM(viewed) > 1000
ORDER BY view_to_cart_rate ASC
LIMIT 100

-- how many brands are there?--
SELECT COUNT(*)
FROM (
      SELECT brand
      FROM ecommerce_funnel.events_clean
      GROUP BY brand
)

-- find avg view count to find meaningful enough brands to analyze --
SELECT AVG(view_count)
FROM (
SELECT 
    brand,
    COUNT(CASE WHEN event_type = 'view' THEN 1 END) AS view_count
FROM ecommerce_funnel.events_clean
WHERE brand IS NOT NULL
GROUP BY brand
ORDER BY view_count ASC
)

-- PRICE BUCKETS BY CONVERSION --
-- price distribution
SELECT 
    MIN(price) AS min_price,
    MAX(price) AS max_price,
    AVG(price) AS avg_price,
    APPROX_QUANTILES(price, 4)[OFFSET(1)] AS p25,
    APPROX_QUANTILES(price, 4)[OFFSET(2)] AS p50,
    APPROX_QUANTILES(price, 4)[OFFSET(3)] AS p75
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase'

-- price buckets --
SELECT
      CASE 
      WHEN price < 26 THEN 'Budget (Under $26)'
      WHEN price BETWEEN 26 AND 64 THEN 'Mid-Range ($26-$64)'
      WHEN price BETWEEN 64 AND 203 THEN 'Premium ($64-$203)'
      WHEN price > 203 THEN 'High-End ($203+)'
      END AS price_bucket

WITH session_funnel AS (
SELECT
      user_session,
      MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
      MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS carted,
      MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS purchased,
      CASE WHEN AVG(price) < 26 THEN 'Budget (Under $26)'
           WHEN AVG(price) BETWEEN 26 AND 64 THEN 'Mid-Range ($26-$64)'
           WHEN AVG(price) BETWEEN 64 AND 203 THEN 'Premium ($64-$203)'
           WHEN AVG(price) > 203 THEN 'High-End ($203+)'
           END AS price_bucket
FROM ecommerce_funnel.events_clean
WHERE user_session IS NOT NULL 
GROUP BY user_session
)

SELECT
      price_bucket,
      COUNT(*) AS sessions,
      SUM(viewed) AS view_sessions,
      SUM(carted) AS carted_sessions,
      SUM(purchased) AS purchased_sessions,
      SAFE_DIVIDE(SUM(carted), SUM(viewed)) AS view_to_cart_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(carted)) AS cart_to_purchase_rate,
      SAFE_DIVIDE(SUM(purchased), SUM(viewed)) AS view_to_purchase_rate
FROM session_funnel 
GROUP BY price_bucket
ORDER BY view_to_cart_rate ASC


--REVENUE ANALYSIS--
-- what is revenue? --
SELECT SUM(price) AS revenue
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase'

-- revenue by category --

SELECT
      SPLIT(category_code, '.')[OFFSET(0)] AS general_category,
      SUM(price) AS revenue
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase' AND  category_code IS NOT NULL
GROUP BY general_category
ORDER BY revenue DESC
LIMIT 20

-- revenue by brand --
SELECT 
      brand,
      SUM(price) AS revenue,
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase' AND brand IS NOT NULL
GROUP BY brand
ORDER BY revenue DESC
LIMIT 50

-- revenue by price bucket --
SELECT
      CASE 
            WHEN price < 26 THEN 'Budget (Under $26)'
            WHEN price BETWEEN 26 AND 64 THEN 'Mid-Range ($26-$64)'
            WHEN price BETWEEN 64 AND 203 THEN 'Premium ($64-$203)'
            WHEN price > 203 THEN 'High-End ($203+)'
            END AS price_bucket,
      SUM(price) AS revenue
FROM ecommerce_funnel.events_clean
WHERE event_type = 'purchase'
GROUP BY price_bucket
ORDER BY revenue DESC


--average order value --
SELECT 
      ROUND(SUM(session_revenue) / COUNT(*), 2) AS average_order_value
FROM(
SELECT 
    user_session,
    SUM(price) AS session_revenue
FROM ecommerce_funnel.events_clean 
WHERE event_type = 'purchase' AND user_session IS NOT NULL
GROUP BY user_session
);

-- average number of purchases --
SELECT AVG(purchase_per_session) AS avg_number_purchases
FROM (
SELECT 
    user_session,
    COUNT(*) AS purchase_per_session
FROM ecommerce_funnel.events_clean 
WHERE event_type = 'purchase' AND user_session IS NOT NULL
GROUP BY user_session
);


-- USER BEHAVIOR ANALYSIS --

--how many sessions before purchase?--
WITH user_sessions AS (
    SELECT
        user_id,
        COUNT(DISTINCT user_session) AS total_sessions,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchased
    FROM ecommerce_funnel.events_clean
    GROUP BY user_id
)

SELECT
    total_sessions,
    COUNT(user_id) AS user_count,
    ROUND(COUNT(user_id) * 100.0 / SUM(COUNT(user_id)) OVER(), 2) AS pct_of_users
FROM user_sessions
WHERE has_purchased = 1
GROUP BY total_sessions
ORDER BY total_sessions ASC


-- repeat and one time users--
WITH user_purchases AS (
    SELECT
        user_id,
        COUNT(DISTINCT user_session) AS purchase_sessions
    FROM ecommerce_funnel.events_clean
    WHERE event_type = 'purchase'
    GROUP BY user_id
)

SELECT
    CASE WHEN purchase_sessions = 1 THEN 'One-Time Buyer'
         ELSE 'Repeat Buyer'
    END AS buyer_type,
    COUNT(user_id) AS user_count,
    ROUND(COUNT(user_id) * 100.0 / SUM(COUNT(user_id)) OVER(), 2) AS pct_of_users
FROM user_purchases
GROUP BY buyer_type


-- do budget products have high views -- 
WITH session_funnel AS (
SELECT
      CASE 
            WHEN price < 26 THEN 'Budget (Under $26)'
            WHEN price BETWEEN 26 AND 64 THEN 'Mid-Range ($26-$64)'
            WHEN price BETWEEN 64 AND 203 THEN 'Premium ($64-$203)'
            WHEN price > 203 THEN 'High-End ($203+)'
            END AS price_bucket,
      COUNT(event_type)
FROM ecommerce_funnel.events_clean
WHERE event_type = 'view'
GROUP BY price_bucket
ORDER BY COUNT(event_type) DESC
)

SELECT *
FROM session_funnel


-- CREATING DATA VIEWS FOR TABLEAU VISUALIZATION -- 

-- FUNNEL VIEW -- 
CREATE OR REPLACE VIEW ecommerce_funnel.vw_funnel AS 
WITH session_funnel AS (
    SELECT
        user_session,
        MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
        MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase
    FROM ecommerce_funnel.events_clean
    WHERE user_session IS NOT NULL
    GROUP BY user_session
)

SELECT 'View' AS stage, 1 AS stage_order, COUNT(*) AS session_count
FROM session_funnel WHERE has_view = 1

UNION ALL

SELECT 'Cart' AS stage, 2 AS stage_order, COUNT(*) AS session_count
FROM session_funnel WHERE has_cart = 1

UNION ALL

SELECT 'Purchase' AS stage, 3 AS stage_order, COUNT(*) AS session_count
FROM session_funnel WHERE has_purchase = 1

-- PRICE VIEW --
CREATE OR REPLACE VIEW ecommerce_funnel.vw_price_tier AS

WITH session_funnel AS (
    SELECT
        user_session,
        MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
        MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
        SUM(CASE WHEN event_type = 'purchase' THEN price ELSE 0 END) AS session_revenue,
        CASE
            WHEN AVG(price) < 26 THEN 'Budget'
            WHEN AVG(price) BETWEEN 26 AND 64 THEN 'Mid-Range'
            WHEN AVG(price) BETWEEN 64 AND 203 THEN 'Premium'
            WHEN AVG(price) > 203 THEN 'High-End'
        END AS price_bucket
    FROM ecommerce_funnel.events_clean
    WHERE user_session IS NOT NULL
    GROUP BY user_session
)

SELECT
    price_bucket,
    COUNT(CASE WHEN has_view = 1 THEN 1 END) AS view_sessions,
    COUNT(CASE WHEN has_cart = 1 THEN 1 END) AS cart_sessions,
    COUNT(CASE WHEN has_purchase = 1 THEN 1 END) AS purchase_sessions,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_cart = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_cart_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_purchase_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_cart = 1 THEN 1 END)) * 100, 2) AS cart_to_purchase_rate,
    ROUND(SUM(session_revenue), 2) AS total_revenue
FROM session_funnel
WHERE price_bucket IS NOT NULL
GROUP BY price_bucket

SELECT *
FROM ecommerce_funnel.vw_price_tier

-- CATEGORY VIEW --
CREATE OR REPLACE VIEW ecommerce_funnel.vw_category AS

WITH session_funnel AS (
    SELECT
        user_session,
        SPLIT(category_code, '.')[OFFSET(0)] AS broad_category,
        MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
        MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
        SUM(CASE WHEN event_type = 'purchase' THEN price ELSE 0 END) AS session_revenue
    FROM ecommerce_funnel.events_clean
    WHERE user_session IS NOT NULL
    AND category_code IS NOT NULL
    GROUP BY user_session, broad_category
)

SELECT
    broad_category,
    COUNT(CASE WHEN has_view = 1 THEN 1 END) AS view_sessions,
    COUNT(CASE WHEN has_cart = 1 THEN 1 END) AS cart_sessions,
    COUNT(CASE WHEN has_purchase = 1 THEN 1 END) AS purchase_sessions,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_cart = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_cart_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_purchase_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_cart = 1 THEN 1 END)) * 100, 2) AS cart_to_purchase_rate,
    ROUND(SUM(session_revenue), 2) AS total_revenue
FROM session_funnel
WHERE broad_category IS NOT NULL
AND broad_category != ''
GROUP BY broad_category
ORDER BY total_revenue DESC

SELECT *
FROM ecommerce_funnel.vw_category

-- BRAND VIEW --
CREATE OR REPLACE VIEW ecommerce_funnel.vw_brand AS

WITH session_funnel AS (
    SELECT
        user_session,
        brand,
        MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
        MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
        SUM(CASE WHEN event_type = 'purchase' THEN price ELSE 0 END) AS session_revenue
    FROM ecommerce_funnel.events_clean
    WHERE user_session IS NOT NULL
    AND brand IS NOT NULL
    GROUP BY user_session, brand
)

SELECT
    brand,
    COUNT(CASE WHEN has_view = 1 THEN 1 END) AS view_sessions,
    COUNT(CASE WHEN has_cart = 1 THEN 1 END) AS cart_sessions,
    COUNT(CASE WHEN has_purchase = 1 THEN 1 END) AS purchase_sessions,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_cart = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_cart_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_purchase_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_cart = 1 THEN 1 END)) * 100, 2) AS cart_to_purchase_rate,
    ROUND(SUM(session_revenue), 2) AS total_revenue
FROM session_funnel
WHERE brand IS NOT NULL
GROUP BY brand
HAVING COUNT(CASE WHEN has_view = 1 THEN 1 END) >= 500
ORDER BY total_revenue DESC

SELECT * FROM ecommerce_funnel.vw_funnel LIMIT 5
SELECT SESSION_USER()

SELECT COUNT(*) AS row_count
FROM ecommerce_funnel.events

-- REVENUE UPLIFT BY RECOMMENDATIONS --
-- 01. BUDGET TO HIGH END -- 
WITH session_funnel AS (
    SELECT
        user_session,
        MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
        MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
        SUM(CASE WHEN event_type = 'purchase' THEN price ELSE 0 END) AS session_revenue,
        CASE
            WHEN AVG(price) < 26 THEN 'Budget'
            WHEN AVG(price) BETWEEN 26 AND 64 THEN 'Mid-Range'
            WHEN AVG(price) BETWEEN 64 AND 203 THEN 'Premium'
            WHEN AVG(price) > 203 THEN 'High-End'
        END AS price_bucket
    FROM ecommerce_funnel.events_clean
    WHERE user_session IS NOT NULL
    GROUP BY user_session
)


SELECT
  price_bucket,
  COUNT(DISTINCT user_session) AS sessions,
  ROUND(COUNT(DISTINCT user_session) * 100.0 / 
    SUM(COUNT(DISTINCT user_session)) OVER(), 2) AS pct_of_sessions
FROM session_funnel
GROUP BY price_bucket
ORDER BY pct_of_sessions

-- TARGET ELEC, AUTO, CONSTRUCTION --
WITH session_funnel AS (
SELECT
        user_session,
        SPLIT(category_code, '.')[OFFSET(0)] AS broad_category,
        MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS has_view,
        MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) AS has_cart,
        MAX(CASE WHEN event_type = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
        SUM(CASE WHEN event_type = 'purchase' THEN price ELSE 0 END) AS session_revenue
    FROM ecommerce_funnel.events_clean
    WHERE user_session IS NOT NULL
    AND category_code IS NOT NULL
    GROUP BY user_session, broad_category
)

SELECT
    broad_category,
    COUNT(CASE WHEN has_view = 1 THEN 1 END) AS view_sessions,
    COUNT(CASE WHEN has_cart = 1 THEN 1 END) AS cart_sessions,
    COUNT(CASE WHEN has_purchase = 1 THEN 1 END) AS purchase_sessions,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_cart = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_cart_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_view = 1 THEN 1 END)) * 100, 2) AS view_to_purchase_rate,
    ROUND(SAFE_DIVIDE(COUNT(CASE WHEN has_purchase = 1 THEN 1 END),
        COUNT(CASE WHEN has_cart = 1 THEN 1 END)) * 100, 2) AS cart_to_purchase_rate,
    ROUND(SUM(session_revenue), 2) AS total_revenue
FROM session_funnel
WHERE broad_category IS NOT NULL
AND broad_category != ''
GROUP BY broad_category
ORDER BY total_revenue DESC

