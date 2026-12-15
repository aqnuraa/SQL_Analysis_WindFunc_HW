-- ============================================================================
-- Task 1: Top 5 customers per sales channel with share of channel total
-- Approach: Aggregate sales per channel and customer first, then use
-- PARTITION BY window functions without a window frame to get channel totals
-- and rank customers cleanly.
-- ============================================================================
WITH channel_customer_totals AS (
    SELECT
        ch.channel_desc,
        c.cust_id,
        c.cust_last_name,
        c.cust_first_name,
        SUM(s.amount_sold) AS total_sales
    FROM sh.sales s
    JOIN sh.customers c ON s.cust_id = c.cust_id
    JOIN sh.channels ch ON s.channel_id = ch.channel_id
    GROUP BY
        ch.channel_desc,
        c.cust_id,
        c.cust_last_name,
        c.cust_first_name
),
ranked_customers AS (
    SELECT
        channel_desc,
        cust_last_name,
        cust_first_name,
        total_sales,
        SUM(total_sales) OVER (PARTITION BY channel_desc) AS channel_total,
        ROW_NUMBER() OVER (
            PARTITION BY channel_desc
            ORDER BY total_sales DESC, cust_id ASC
        ) AS channel_rank
    FROM channel_customer_totals
)
SELECT
    channel_desc,
    cust_last_name,
    cust_first_name,
    TO_CHAR(ROUND(total_sales, 2), 'FM999999990.00') AS amount_sold,
    TO_CHAR(
        ROUND((total_sales / NULLIF(channel_total, 0)) * 100, 4),
        'FM990.0000'
    ) || ' %' AS sales_percentage
FROM ranked_customers
WHERE channel_rank <= 5
ORDER BY
    channel_desc ASC,
    total_sales DESC,
    cust_last_name ASC,
    cust_first_name ASC;


-- ============================================================================
-- Task 2: Photo category sales in Asia for 2000 by quarter + YEAR_SUM
-- Approach: Use PostgreSQL's crosstab() with an explicit quarter list so all
-- four quarters appear consistently, then compute YEAR_SUM and sort descending.
-- Requires: CREATE EXTENSION IF NOT EXISTS tablefunc;
-- ============================================================================
WITH quarterly_sales AS (
    SELECT
        product_name,
        COALESCE(q1, 0) AS q1_val,
        COALESCE(q2, 0) AS q2_val,
        COALESCE(q3, 0) AS q3_val,
        COALESCE(q4, 0) AS q4_val,
        COALESCE(q1, 0) + COALESCE(q2, 0) + COALESCE(q3, 0) + COALESCE(q4, 0) AS year_sum_val
    FROM crosstab(
        $$
        SELECT
            p.prod_name AS product_name,
            'q' || EXTRACT(QUARTER FROM t.time_id)::INT AS quarter_col,
            SUM(s.amount_sold)::NUMERIC AS sales_sum
        FROM sh.sales s
        JOIN sh.products p ON s.prod_id = p.prod_id
        JOIN sh.times t ON s.time_id = t.time_id
        JOIN sh.customers c ON s.cust_id = c.cust_id
        JOIN sh.countries co ON c.country_id = co.country_id
        WHERE p.prod_category = 'Photo'
          AND co.country_region = 'Asia'
          AND t.calendar_year = 2000
        GROUP BY
            p.prod_name,
            EXTRACT(QUARTER FROM t.time_id)
        ORDER BY 1, 2
        $$,
        $$ VALUES ('q1'::TEXT), ('q2'::TEXT), ('q3'::TEXT), ('q4'::TEXT) $$
    ) AS ct (
        product_name TEXT,
        q1 NUMERIC,
        q2 NUMERIC,
        q3 NUMERIC,
        q4 NUMERIC
    )
)
SELECT
    product_name,
    TO_CHAR(ROUND(q1_val, 2), 'FM999999990.00') AS q1,
    TO_CHAR(ROUND(q2_val, 2), 'FM999999990.00') AS q2,
    TO_CHAR(ROUND(q3_val, 2), 'FM999999990.00') AS q3,
    TO_CHAR(ROUND(q4_val, 2), 'FM999999990.00') AS q4,
    TO_CHAR(ROUND(year_sum_val, 2), 'FM999999990.00') AS "YEAR_SUM"
FROM quarterly_sales
ORDER BY
    year_sum_val DESC,
    product_name ASC;


-- ============================================================================
-- Task 3: Top 300 customers in (1998, 1999, 2001) categorized by channel
-- Approach: Rank customers by combined sales across 1998, 1999, and 2001
-- using DENSE_RANK() without a window frame, then aggregate those top 300
-- customers by channel within the same years.
-- ============================================================================
WITH target_year_customer_sales AS (
    SELECT
        s.cust_id,
        SUM(s.amount_sold) AS combined_sales
    FROM sh.sales s
    JOIN sh.times t ON s.time_id = t.time_id
    WHERE t.calendar_year IN (1998, 1999, 2001)
    GROUP BY s.cust_id
),
top_300_cust_ids AS (
    SELECT cust_id
    FROM (
        SELECT
            cust_id,
            DENSE_RANK() OVER (ORDER BY combined_sales DESC) AS rnk
        FROM target_year_customer_sales
    ) ranked
    WHERE rnk <= 300
)
SELECT
    ch.channel_desc,
    c.cust_id,
    c.cust_last_name,
    c.cust_first_name,
    TO_CHAR(ROUND(SUM(s.amount_sold), 2), 'FM999999990.00') AS amount_sold
FROM sh.sales s
JOIN top_300_cust_ids top_c ON s.cust_id = top_c.cust_id
JOIN sh.customers c ON s.cust_id = c.cust_id
JOIN sh.channels ch ON s.channel_id = ch.channel_id
JOIN sh.times t ON s.time_id = t.time_id
WHERE t.calendar_year IN (1998, 1999, 2001)
GROUP BY
    ch.channel_desc,
    c.cust_id,
    c.cust_last_name,
    c.cust_first_name
ORDER BY
    ch.channel_desc ASC,
    SUM(s.amount_sold) DESC,
    c.cust_id ASC;


-- ============================================================================
-- Task 4: Jan–Mar 2000 sales by month & category (Americas vs Europe)
-- Approach: Use conditional SUM(CASE ...) to pivot Americas and Europe into
-- separate columns in a single scan, ordered by month and category name.
-- ============================================================================
SELECT
    t.calendar_month_desc,
    p.prod_category,
    TO_CHAR(
        ROUND(
            SUM(CASE WHEN co.country_region = 'Americas' THEN s.amount_sold ELSE 0 END),
            0
        ),
        'FM999,999,990'
    ) AS "Americas SALES",
    TO_CHAR(
        ROUND(
            SUM(CASE WHEN co.country_region = 'Europe' THEN s.amount_sold ELSE 0 END),
            0
        ),
        'FM999,999,990'
    ) AS "Europe SALES"
FROM sh.sales s
JOIN sh.products p ON s.prod_id = p.prod_id
JOIN sh.times t ON s.time_id = t.time_id
JOIN sh.customers c ON s.cust_id = c.cust_id
JOIN sh.countries co ON c.country_id = co.country_id
WHERE t.calendar_year = 2000
  AND t.calendar_month_number IN (1, 2, 3)
  AND co.country_region IN ('Americas', 'Europe')
GROUP BY
    t.calendar_month_desc,
    p.prod_category
ORDER BY
    t.calendar_month_desc ASC,
    p.prod_category ASC;
