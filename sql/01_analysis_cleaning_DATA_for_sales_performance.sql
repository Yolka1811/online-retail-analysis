DROP TABLE IF EXISTS online_retail_raw;

CREATE TABLE online_retail_raw (
    invoice VARCHAR(20),
    stock_code VARCHAR(20),
    description TEXT,
    quantity INTEGER,
    invoice_date TIMESTAMP,
    price NUMERIC,
    customer_id NUMERIC,
    country VARCHAR(50)
);

-- Data import
-- Source: Kaggle "Online Retail II UCI" (online_retail_II.csv)
-- Imported via pgAdmin Import/Export tool
-- Settings: CSV format, header row, comma delimiter, UTF8 encoding
-- Empty values in Customer ID were loaded as NULL
-- Raw table keeps data exactly as in the source file (no rounding, no cleaning)

-- Check row count after import

SELECT
    COUNT(*)
FROM online_retail_raw;

-- 1,067,371 rows, matches the source file

-- Check prices with more than 2 decimal places
-- Purpose: confirm that the price column type keeps the source values without rounding

SELECT *
FROM online_retail_raw
WHERE scale(price) > 2;

-- Result: 18 rows, all with stock_code PADS and price 0.001
-- A common money type NUMERIC(10, 2) would silently round these prices to 0.00,
-- and they would look like free items in the price = 0 check
-- Therefore price is stored as NUMERIC without precision limits
-- Impact on total revenue is negligible; PADS will be reviewed during the product analysis



-- 1. Data Understanding & Data Quality

--- 1.1 Check duplicates

SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT (invoice, stock_code, description, quantity,
                    invoice_date, price, customer_id, country)) AS unique_rows,
    COUNT(*) -
    COUNT(DISTINCT (invoice, stock_code, description, quantity,
                    invoice_date, price, customer_id, country)) AS duplicates
FROM online_retail_raw;

-- 34,335 exact duplicates found (their nature is investigated below)

-- Revenue impact of exact duplicates

WITH dup_groups AS (
	SELECT 
		*,
		COUNT(*) AS dup_count
	FROM online_retail_raw
	GROUP BY invoice, stock_code, description, quantity,
                    invoice_date, price, customer_id, country
	HAVING COUNT(*) > 1
),

count_of_dup AS (
	SELECT
		SUM(price*quantity*(dup_count-1)) AS dup_revenue
	FROM dup_groups
),

total_rev AS (
	SELECT
		SUM(price*quantity) AS total_revenue
	FROM online_retail_raw
)

SELECT
	dup_revenue,
	total_revenue,
	ROUND(100 * dup_revenue / total_revenue,2) AS dup_revenue_pct
FROM count_of_dup
CROSS JOIN total_rev;

-- Only extra copies are counted (dup_count - 1); the first occurrence is treated as a valid row
-- Extra copies revenue: 431,716.87
-- Total raw net revenue: 19,287,250.57 (includes cancellations and service rows)
-- Share of revenue: 2.24%
-- The impact is noticeable (2.24% of revenue), so the nature of duplicates needs further investigation:
-- next step is to check whether the same product appears in one invoice with different quantities


-- Check whether the same product appears in one invoice as several different lines
-- Step 1: keep only distinct (invoice, stock_code, price, quantity) combinations
-- Step 2: select invoice + product combinations with more than one distinct combination
-- Combinations with exact duplicates only (e.g. 2 and 2) are not included here

WITH dup_groups AS (
    SELECT
        invoice,
        stock_code,
        price,
        quantity
    FROM online_retail_raw
    GROUP BY invoice, stock_code, price, quantity
),

not_dup_repeat_stock_code AS (
    SELECT
        invoice,
        stock_code,
        COUNT(stock_code) AS not_dup_count
    FROM dup_groups
    GROUP BY invoice, stock_code
    HAVING COUNT(stock_code) > 1
)

SELECT
    d.invoice,
    d.stock_code,
    r.price,
    r.quantity
FROM not_dup_repeat_stock_code d
LEFT JOIN online_retail_raw r
    ON d.invoice = r.invoice AND d.stock_code = r.stock_code
ORDER BY d.invoice, d.stock_code;

-- Result: more than 1,000 rows
-- The same product can be recorded in one invoice as several lines
-- with different quantities (and sometimes different prices)
-- Example: invoice 489536, stock_code 21791, quantities 2, 6, 2, 1

SELECT *
FROM online_retail_raw
WHERE invoice = '489536' AND stock_code = '21791'
ORDER BY stock_code;

-- Detailed view of the example combination: quantities 2, 6, 2, 1, same invoice time
-- invoice_date belongs to the whole invoice, so all its lines share the same time

-- Hypothesis: the system may record each addition of a product as a separate line,
-- so exact duplicates could be real repeated additions, not technical errors
-- Next step: measure how common this pattern is (categories A, B, C)

-- Measure how common multi-line records are
-- Unit of analysis: invoice-product combination (one invoice + one stock_code),
-- which can contain one or several lines
-- Each combination is assigned to one category:
--   A: recorded in one line
--   B: several lines, at least two different (price, quantity) combinations
--   C: several lines, all identical (exact duplicates only)
-- Control check: A + B + C = total combinations

WITH count_groups_inv_stock_code AS (
    SELECT
        invoice,
        stock_code,
        price,
        quantity,
		COUNT(*) AS count_dup
    FROM online_retail_raw
    GROUP BY invoice, stock_code, price, quantity
),

pair_stats AS (	
    SELECT
        invoice,
        stock_code,
		SUM(count_dup) AS total_rows,
        COUNT(*) AS distinct_combos
    FROM count_groups_inv_stock_code
    GROUP BY invoice, stock_code
    
),

group_a_b_c AS (
	SELECT
		COUNT(*) FILTER (WHERE total_rows = 1 AND distinct_combos = 1) AS a_pairs,
		COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos > 1) AS b_pairs,
    	COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos = 1 ) AS c_pairs,
		COUNT(*) AS total_pairs
	FROM pair_stats
)

SELECT
	a_pairs,
	b_pairs,
	c_pairs,
	a_pairs + b_pairs + c_pairs AS a_plus_b_plus_c,
	total_pairs,
	ROUND(100.0 * b_pairs / total_pairs, 2) AS pairs_b_by_total_pct,
	ROUND(100.0 * b_pairs / (b_pairs + c_pairs),2) AS pairs_b_by_dup_pct
FROM group_a_b_c;

-- Result:
--   A: 978,786 | B: 11,158 | C: 31,480 | total: 1,021,424 (control check passed)
--   B is 1.09% of all combinations: multi-line records with different values are rare
--   Among repeated combinations (B + C), only 26.17% are B, 73.83% are C

-- Conclusion: the hypothesis is not supported
-- Identical repeats are about 3 times more common than different ones,
-- which points to technical duplication rather than real repeated additions
-- Note: this share was later found to be inflated by the overlap period (see re-check below)
-- Next step: check whether duplicates affect whole invoices

-- Check whether duplicates affect whole invoices
-- For each invoice: share of combinations with exact duplicates only (category C)

WITH count_groups_inv_stock_code AS (
    SELECT
        invoice,
        stock_code,
        price,
        quantity,
        COUNT(*) AS count_dup
    FROM online_retail_raw
    GROUP BY invoice, stock_code, price, quantity
),

pair_stats AS (    
    SELECT
        invoice,
        stock_code,
        SUM(count_dup) AS total_rows,
        COUNT(*) AS distinct_combos
    FROM count_groups_inv_stock_code
    GROUP BY invoice, stock_code
),

group_per_invoice AS (
    SELECT
        invoice,
        COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos = 1) AS c_pairs,
        COUNT(*) AS total_pairs
    FROM pair_stats
    GROUP BY invoice
),

pct_dup_per_invoice AS (
    SELECT
        ROUND(100.0 * c_pairs / total_pairs, 2) AS dup_per_invoice_pct
    FROM group_per_invoice
)

SELECT
    COUNT(*) FILTER (WHERE dup_per_invoice_pct = 0) AS pct_zero_0,
    COUNT(*) FILTER (WHERE dup_per_invoice_pct > 0  AND dup_per_invoice_pct < 25)  AS pct_above_0_below_25,
    COUNT(*) FILTER (WHERE dup_per_invoice_pct >= 25 AND dup_per_invoice_pct < 50)  AS pct_25_below_50,
    COUNT(*) FILTER (WHERE dup_per_invoice_pct >= 50 AND dup_per_invoice_pct < 80)  AS pct_50_below_80,
    COUNT(*) FILTER (WHERE dup_per_invoice_pct >= 80 AND dup_per_invoice_pct < 100) AS pct_80_below_100,
    COUNT(*) FILTER (WHERE dup_per_invoice_pct = 100) AS pct_full,
    COUNT(*) AS total_invoices
FROM pct_dup_per_invoice;


-- Result:
--   0%: 48,343 | above 0, below 25%: 4,154 | 25-50%: 25 | 50-80%: 10 | 80-100%: 100 | 100%: 996
--   Total: 53,628 invoices (control check passed)
-- The distribution has two separate groups:
--   - invoices with a few duplicated products (mostly below 25%)
--   - almost fully duplicated invoices (1,096 invoices at 80% and above)
-- Almost no invoices between 25% and 80% (35 in total)
-- The 80% threshold is chosen in this empty zone to separate the two groups

-- Note: an invoice with only one product also gets 100%,
-- so large fully duplicated invoices are the strongest evidence

-- List invoices where more than 80% of products are exact duplicates (category C)
-- Purpose: find invoices that look fully recorded twice
-- and check whether they are random or grouped together

WITH count_groups_inv_stock_code AS (
    SELECT
        invoice,
        stock_code,
        price,
        quantity,
		COUNT(*) AS count_dup
    FROM online_retail_raw
    GROUP BY invoice, stock_code, price, quantity
),

pair_stats AS (	
    SELECT
        invoice,
        stock_code,
		SUM(count_dup) AS total_rows,
        COUNT(*) AS distinct_combos
    FROM count_groups_inv_stock_code
    GROUP BY invoice, stock_code
),

group_per_invoice AS (
	SELECT
		invoice,
    	COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos = 1 ) AS c_pairs,
		COUNT(*) AS total_pairs
	FROM pair_stats
	GROUP BY invoice
)

SELECT
	invoice,
	total_pairs,
	ROUND(100.0 * c_pairs/total_pairs,2) AS dup_per_invoice_pct
FROM group_per_invoice
WHERE ROUND(100.0 * c_pairs/total_pairs,2) > 80.0
ORDER BY invoice;

-- Result:
--   Large invoices are also fully duplicated (e.g. 536592 with 590 products, 536591 with 40)
--   Fully duplicated invoices often go in a row (e.g. 536520 - 536641, about 120 invoices)
--   Consecutive invoice numbers suggest a technical problem during a period of time,
--   not random customer behaviour

SELECT *
FROM online_retail_raw
WHERE invoice = '536592'
ORDER BY stock_code;

-- Example: invoice 536592 (2010-12-01), from the list above:
-- 590 products, 99.66% of them recorded twice with identical values
-- A real customer would not add 590 products twice
-- This looks like the whole invoice was recorded twice

-- Hypothesis: the dataset may have been built from two parts (2009-2010 and 2010-2011)
-- The Kaggle description does not mention this, so the hypothesis is tested on the data only
-- If the date ranges of the parts overlap, invoices from the overlapping period
-- appear twice after the parts were combined into one file
-- Next step: check the date range of fully duplicated invoices

-- Date range of invoices with more than 80% duplicated products

WITH count_groups_inv_stock_code AS (
    SELECT
		MIN(invoice_date) AS invoice_dt,
        invoice,
        stock_code,
        price,
        quantity,
		COUNT(*) AS count_dup
    FROM online_retail_raw
    GROUP BY invoice, stock_code, price, quantity
),

pair_stats AS (	
    SELECT
        invoice,
        stock_code,
		MIN(invoice_dt) AS invoice_dt,
		SUM(count_dup) AS total_rows,
        COUNT(*) AS distinct_combos
    FROM count_groups_inv_stock_code
    GROUP BY invoice, stock_code
),

group_per_invoice AS (
	SELECT
		invoice,
		MIN(invoice_dt) AS invoice_dt,
    	COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos = 1 ) AS c_pairs,
		COUNT(*) AS total_pairs
	FROM pair_stats
	GROUP BY invoice
),

dup_per_invoice_pct_above_80 AS (
	SELECT
		invoice,
		invoice_dt,
		total_pairs,
		c_pairs,
		ROUND(100.0 * c_pairs/total_pairs,2) AS dup_per_invoice_pct
	FROM group_per_invoice
	WHERE ROUND(100.0 * c_pairs/total_pairs,2) > 80.0
)

SELECT
	MIN(invoice_dt) AS min_date,
	MAX(invoice_dt) AS max_date,
	SUM(c_pairs) AS count_c_pairs
FROM dup_per_invoice_pct_above_80;

-- Result: from 2010-05-09 to 2011-12-06, 21,610 duplicated combinations
-- Duplicates are not limited to December 2010, so the hypothesis is not confirmed in its simple form
-- However, MIN and MAX show only extreme values, not where most duplicates are
-- Next step: distribution of duplicated invoices by month

-- Distribution of fully duplicated invoices (> 80% of products in category C) by month
-- Purpose: check whether these invoices are concentrated in one period

WITH count_groups_inv_stock_code AS (
    SELECT
		MIN(DATE_TRUNC('month', invoice_date)) AS invoice_dt,
        invoice,
        stock_code,
        price,
        quantity,
		COUNT(*) AS count_dup
    FROM online_retail_raw
    GROUP BY invoice, stock_code, price, quantity
),

pair_stats AS (	
    SELECT
        invoice,
        stock_code,
		MIN(invoice_dt) AS invoice_dt,
		SUM(count_dup) AS total_rows,
        COUNT(*) AS distinct_combos
    FROM count_groups_inv_stock_code
    GROUP BY invoice, stock_code
),

group_per_invoice AS (
	SELECT
		invoice,
		MIN(invoice_dt) AS invoice_dt,
    	COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos = 1 ) AS c_pairs,
		COUNT(*) AS total_pairs
	FROM pair_stats
	GROUP BY invoice
),

dup_per_invoice_pct_above_80 AS (
	SELECT
		invoice,
		invoice_dt,
		total_pairs,
		c_pairs,
		ROUND(100.0 * c_pairs/total_pairs,2) AS dup_per_invoice_pct
	FROM group_per_invoice
	WHERE ROUND(100.0 * c_pairs/total_pairs,2) > 80.0
),

count_c_pairs_per_month AS (
	SELECT
		invoice_dt,
		SUM(c_pairs) AS count_c_pairs
	FROM dup_per_invoice_pct_above_80
	GROUP BY invoice_dt
)

SELECT
	TO_CHAR(invoice_dt, 'YYYY-MM') AS invoice_month,
	count_c_pairs,
	ROUND(100.0 * count_c_pairs / 
							(SELECT
								SUM(count_c_pairs)
							FROM count_c_pairs_per_month)
			,2 ) AS count_c_pairs_pct
FROM count_c_pairs_per_month
ORDER BY invoice_dt;


-- Result:
--   21,610 duplicated combinations in these invoices
--   2010-12: 21,573 combinations (99.83%)
--   All other months: from 1 to 26 combinations each
-- Fully duplicated invoices are almost entirely in December 2010


-- Distribution of all extra copies (dup_count - 1) by month, without the 80% filter
-- Purpose: check whether December 2010 explains most of all 34,335 duplicates

WITH dup_groups AS (
	SELECT 
		DATE_TRUNC('month', invoice_date) AS invoice_dt,
		COUNT(*) AS dup_count
	FROM online_retail_raw
	GROUP BY invoice, stock_code, description, quantity,
                    invoice_date, price, customer_id, country
	HAVING COUNT(*) > 1
),

count_of_dup_per_month AS (
	SELECT
		invoice_dt,
		SUM(dup_count-1) AS count_dup
	FROM dup_groups
	GROUP BY invoice_dt
),

count_total_dup AS (
	SELECT
		invoice_dt,
		count_dup,
		SUM(count_dup) OVER() AS total_dup
	FROM count_of_dup_per_month
)

SELECT
	TO_CHAR(invoice_dt, 'YYYY-MM') AS invoice_month,
	count_dup,
	total_dup,
	ROUND(100 * count_dup / total_dup, 2) AS dup_pct
FROM count_total_dup
ORDER BY invoice_dt;

-- Result:
--   2010-12: 23,023 extra copies (67.05% of all duplicates)
--   Other months: about 200-1,400 extra copies each
--   Small peaks in October-November of both years (2010-11: 1,431; 2011-11: 1,368)
--   These are peak sales months, so background duplicates grow with the number of invoices

-- Distribution of extra copies in December 2010 by day
-- Purpose: find the exact period of the overlap

WITH dup_groups AS (
	SELECT 
		DATE_TRUNC('day', invoice_date) AS invoice_dt,
		COUNT(*) AS dup_count
	FROM online_retail_raw
	WHERE invoice_date >= '2010-12-01' AND invoice_date < '2011-01-01'
	GROUP BY invoice, stock_code, description, quantity,
                    invoice_date, price, customer_id, country
	HAVING COUNT(*) > 1
),

count_of_dup_per_day AS (
	SELECT
		invoice_dt,
		SUM(dup_count-1) AS count_dup
	FROM dup_groups
	GROUP BY invoice_dt
),

count_total_dup AS (
	SELECT
		invoice_dt,
		count_dup,
		SUM(count_dup) OVER (ORDER BY invoice_dt) AS cumulative_count_dup,
		SUM(count_dup) OVER() AS total_dup
	FROM count_of_dup_per_day
)

SELECT
	TO_CHAR(invoice_dt, 'YYYY-MM-DD') AS invoice_day,
	count_dup,
	cumulative_count_dup,
	total_dup,
	ROUND(100 * count_dup / total_dup, 2) AS dup_pct,
	ROUND(100.0 * SUM(count_dup) OVER (ORDER BY invoice_dt) / total_dup, 2) AS cumulative_dup_pct
FROM count_total_dup
ORDER BY invoice_dt;

-- Result:
--   2010-12-01 to 2010-12-09: 22,844 extra copies (99.22% of December 2010 duplicates)
--   Sharp drop after 2010-12-09: from 2,901 to 31 extra copies per day
--   2010-12-04 is missing from the result: it is a Saturday,
--   and the company does not trade on Saturdays (see 1.5)
-- The sharp boundary points to a technical overlap, not customer behaviour

-- Re-check categories A, B, C without the overlap period (2010-12-01 to 2010-12-09)
-- Purpose: the first A/B/C check included the overlap, where almost all combinations are category C;
-- this check shows the real share of identical copies among background duplicates

WITH count_groups_inv_stock_code AS (
    SELECT
        invoice,
        stock_code,
        price,
        quantity,
		COUNT(*) AS count_dup
    FROM online_retail_raw
	WHERE NOT (invoice_date >= '2010-12-01' AND invoice_date < '2010-12-10')
    GROUP BY invoice, stock_code, price, quantity
),

pair_stats AS (	
    SELECT
        invoice,
        stock_code,
		SUM(count_dup) AS total_rows,
        COUNT(*) AS distinct_combos
    FROM count_groups_inv_stock_code
    GROUP BY invoice, stock_code
    
),

group_a_b_c AS (
	SELECT
		COUNT(*) FILTER (WHERE total_rows = 1 AND distinct_combos = 1) AS a_pairs,
		COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos > 1) AS b_pairs,
    	COUNT(*) FILTER (WHERE total_rows > 1 AND distinct_combos = 1 ) AS c_pairs,
		COUNT(*) AS total_pairs
	FROM pair_stats
)

SELECT
	a_pairs,
	b_pairs,
	c_pairs,
	a_pairs + b_pairs + c_pairs AS a_plus_b_plus_c,
	total_pairs,
	ROUND(100.0 * c_pairs / (b_pairs + c_pairs),2) AS pairs_c_by_dup_pct
FROM group_a_b_c;

-- Result:
--   A: 978,786 | B: 10,897 | C: 9,813 | total: 999,496 (control check passed)
--   Removed by the filter: 21,928 combinations (B: 261, C: 21,667, A: 0)
--
--   A did not change: in 2010-12-01 to 2010-12-09 there is no product recorded in one line only
--   This means the whole overlap period was recorded twice (strongest evidence of the overlap)
--
--   Without the overlap, C is 47.38% of repeated combinations (B: 52.62%)
--   Background repeats are split almost equally between different and identical lines,
--   so the nature of background duplicates is unclear: some may be real repeated additions
--
-- The earlier conclusion (74% of C) was inflated by the overlap period
-- Next step: compare the revenue of overlap duplicates and background duplicates

-- Revenue of extra copies: overlap period vs background duplicates
-- Overlap: 2010-12-01 to 2010-12-09; background: all other dates

WITH dup_groups AS (
	SELECT 
		*,
		COUNT(*) AS dup_count
	FROM online_retail_raw
	GROUP BY invoice, stock_code, description, quantity,
                    invoice_date, price, customer_id, country
	HAVING COUNT(*) > 1
),

dup_typed AS (
	SELECT
		*,
		CASE
    		WHEN invoice_date >= '2010-12-01' AND invoice_date < '2010-12-10' THEN 'overlap'
    		ELSE 'background'
		END AS dup_type
	FROM dup_groups		
),

count_of_dup AS (
	SELECT
		dup_type,
		SUM(price*quantity*(dup_count-1)) AS dup_revenue
	FROM dup_typed
	GROUP BY dup_type
),

total_rev AS (
	SELECT
		SUM(price*quantity) AS total_revenue
	FROM online_retail_raw
)

SELECT
	dup_type,
	dup_revenue,
	total_revenue,
	ROUND(100.0 * dup_revenue / total_revenue, 2) AS dup_revenue_pct
FROM count_of_dup
CROSS JOIN total_rev;

-- Result:
--   overlap:    378,710.08 (1.96% of raw net revenue)
--   background:  53,006.79 (0.27% of raw net revenue)
--   total:      431,716.87 (matches the earlier result, control check passed)
-- Almost all revenue impact of duplicates comes from the overlap period


-- Conclusion on duplicates:
--   1. Overlap period 2010-12-01 to 2010-12-09: 22,844 extra copies (66.53% of all 34,335 duplicates),
--      1.96% of raw net revenue
--      Every product in these days is recorded at least twice (no category A combinations),
--      so the whole period was recorded twice (a technical overlap; the exact cause is unknown)
--   2. Background duplicates: 11,491 extra copies (33.47%), spread over the whole period,
--      0.27% of raw net revenue
--      Without the overlap, repeated combinations are split almost equally (B: 52.62%, C: 47.38%),
--      so their nature is unclear: some may be technical, some real repeated additions
--
-- Decision:
--   - overlap duplicates (2010-12-01 to 2010-12-09) are removed: they are clearly technical
--   - background duplicates are kept and flagged as possible duplicates (is_possible_dup):
--     their nature is ambiguous, and some of them may be real repeated additions
--   - background duplicates are included in all calculations by default;
--     their impact is only 0.27% of revenue, so they do not change the conclusions
--   - the flag allows checking any result without them if needed

-- Intermediate table: online_retail_dedup
-- Overlap duplicates (2010-12-01 to 2010-12-09) are removed with SELECT DISTINCT
-- All other rows are kept as they are (UNION ALL keeps background duplicates)
-- Background duplicates are flagged: is_possible_dup = TRUE for extra copies only,
-- the first occurrence in each group stays FALSE
-- online_retail_raw is not changed

DROP TABLE IF EXISTS online_retail_dedup;

CREATE TABLE online_retail_dedup AS
WITH overlap_removed AS (
	SELECT DISTINCT * 
	FROM online_retail_raw
	WHERE invoice_date >= '2010-12-01' AND invoice_date < '2010-12-10'
	UNION ALL
    	SELECT *
		FROM online_retail_raw
		WHERE NOT(invoice_date >= '2010-12-01' AND invoice_date < '2010-12-10')
)

SELECT
	*,
	ROW_NUMBER() OVER (PARTITION BY invoice, stock_code, description, quantity,
                                 invoice_date, price, customer_id, country) > 1 AS is_possible_dup
FROM overlap_removed;

SELECT
	COUNT(*) AS total_rows,
	COUNT(*) FILTER (WHERE is_possible_dup) AS is_possible_dup_rows
FROM online_retail_dedup;

-- Control check:
--   total rows: 1,044,527 (1,067,371 - 22,844 overlap copies)
--   rows with is_possible_dup = TRUE: 11,491 (all background extra copies)
-- Both numbers match the duplicate analysis above


--- 1.2 Data profile

-- Purpose: get an overview of the main data quality issues before cleaning
-- Nothing is changed here, only counted
-- Checks:
--   - one date and time per invoice
--   - missing values in all columns
--   - date range, negative and zero quantity and price, cancellations ('C')
--   - negative quantity outside cancellations (inventory adjustments)
--   - zero-price rows
--   - non-standard stock codes (service codes)
--   - stock code spelling (letter case and extra spaces)

-- Check that each invoice has only one date and time

SELECT COUNT(*) AS invoices_with_several_dates
FROM (
	SELECT invoice
	FROM online_retail_dedup
	GROUP BY invoice
	HAVING COUNT(DISTINCT invoice_date) > 1
) t;

-- Result: 83 invoices have more than one invoice_date (2 different values each)

-- How large is the difference between the dates within these invoices

SELECT
	invoice,
	COUNT(DISTINCT invoice_date) AS dates,
	MIN(invoice_date) AS first_time,
	MAX(invoice_date) AS last_time,
	MAX(invoice_date) - MIN(invoice_date) AS time_gap
FROM online_retail_dedup
GROUP BY invoice
HAVING COUNT(DISTINCT invoice_date) > 1
ORDER BY time_gap DESC;

-- Result:
--   80 invoices: 1 minute; the other three: 2, 4 and 9 minutes (invoice 529368)
--   all differences are within the same day
-- The invoice was entered over a few minutes, so its lines got slightly different times
-- No impact on daily, weekly or monthly analysis;
-- when one date per invoice is needed, MIN(invoice_date) is used

-- Missing values by column
-- NULL means the value is absent; for text columns empty strings ('' or spaces) are counted too

SELECT
	COUNT(*) FILTER (WHERE invoice IS NULL OR TRIM(invoice) = '') AS null_invoice,
	COUNT(*) FILTER (WHERE stock_code IS NULL OR TRIM(stock_code) = '') AS null_stock_code,
	COUNT(*) FILTER (WHERE description IS NULL OR TRIM(description) = '') AS null_description,
	ROUND(100.0 * COUNT(*) FILTER (WHERE description IS NULL OR TRIM(description) = '') / COUNT(*),2) AS null_description_pct,
	COUNT(*) FILTER (WHERE quantity IS NULL) AS null_quantity,
	COUNT(*) FILTER (WHERE invoice_date IS NULL) AS null_invoice_date,
	COUNT(*) FILTER (WHERE price IS NULL) AS null_price,
	COUNT(*) FILTER (WHERE customer_id IS NULL) AS null_customer_id,
	ROUND(100.0 * COUNT(*) FILTER (WHERE customer_id IS NULL) / COUNT(*),2) AS null_customer_id_pct,
	COUNT(*) FILTER (WHERE country IS NULL OR TRIM(country) = '') AS null_country
FROM online_retail_dedup;
	
-- Result:
--   customer_id: 235,286 missing (22.53% of rows)
--   description: 4,275 missing (0.41% of rows)
--   all other columns: no missing values (no NULL and no empty strings)
-- Missing customer_id does not affect revenue analysis,
-- but these rows cannot be used for customer analysis
-- Missing descriptions will be reviewed in the product analysis

-- Numeric values, dates and cancellations
-- Checks date range, zero and negative quantity/price, and invoices starting with 'C'

SELECT
	MIN(invoice_date) AS min_date,
	MAX(invoice_date) AS max_date,
	COUNT(*) FILTER (WHERE quantity < 0) AS neg_qty,
	ROUND(100.0 * COUNT(*) FILTER (WHERE quantity < 0) / COUNT(*), 2) AS neg_qty_pct,
	COUNT(*) FILTER (WHERE quantity = 0) AS zero_qty,
	COUNT(*) FILTER (WHERE price < 0) AS neg_price,
	ROUND(100.0 * COUNT(*) FILTER (WHERE price < 0) / COUNT(*), 4) AS neg_price_pct,
	COUNT(*) FILTER (WHERE price = 0) AS zero_price,
	ROUND(100.0 * COUNT(*) FILTER (WHERE price = 0) / COUNT(*), 2) AS zero_price_pct,
	COUNT(*) FILTER (WHERE invoice LIKE 'C%') AS cancel,
	ROUND(100.0 * COUNT(*) FILTER (WHERE invoice LIKE 'C%') / COUNT(*), 2) AS cancel_pct
FROM online_retail_dedup;

-- Result:
--   date range: 2009-12-01 to 2011-12-09 (about 2 years)
--   quantity < 0: 22,557 rows (2.16%)
--   quantity = 0: none
--   price < 0: 5 rows (0.0005%)
--   price = 0: 6,023 rows (0.58%)
--   cancellations (invoice starts with 'C'): 19,165 rows (1.83%)
-- Negative quantity rows (22,557) are more than cancellations (19,165),
-- so some rows have negative quantity without 'C' in invoice (exact number checked below: 3,393)
-- Negative and zero prices are not real sales; both are checked below

-- Rows with negative price
-- Purpose: check what these 5 rows are

SELECT
	invoice,
	stock_code,
	description,
	quantity,
	price,
	customer_id,
	invoice_date
FROM online_retail_dedup
WHERE price < 0;

-- Result: 5 rows, all with stock_code B ("Adjust bad debt"), quantity 1, no customer
--   invoices start with 'A' (e.g. A506401), not with 'C' and not with digits
--   prices from -11,062.06 to -53,594.36
-- These are accounting entries (bad debt write-offs), not sales;
-- code B is included in the service codes and flagged as is_service in the clean table

-- Rows with negative quantity that are NOT cancellations (invoice does not start with 'C')
-- Purpose: understand what these rows are
-- LIMIT 50: a sample for visual check

SELECT *
FROM online_retail_dedup
WHERE invoice NOT LIKE 'C%' AND quantity < 0
LIMIT 50;

-- Result (sample):
--   price is 0.0, customer_id is empty, country is United Kingdom
--   description is often empty or contains a short note instead of a product name
-- These rows do not look like sales

-- Distinct descriptions of non-cancellation rows with negative quantity

SELECT 
	DISTINCT description
FROM online_retail_dedup
WHERE invoice NOT LIKE 'C%' AND quantity < 0;

-- Result: the descriptions are internal stock notes, not product names, for example:
--   damaged goods: "Damages", "Water damaged", "crushed boxes", "mouldy, unsaleable."
--   lost or missing stock: "missing", "lost", "can't find", "MIA"
--   thrown away or given away: "thrown away", "Given away", "Donated to The Food Chain charity"
--   stock corrections: "wrong code", "incorrect stock entry.", "reverse previous adjustment", "stock take"
--   sold through other channels as sets: "Dotcom sales", "Amazon sold sets", "ebay sales"
-- These rows are inventory adjustments (write-offs and corrections), not customer transactions

-- Count, customer_id and price for non-cancellation rows with negative quantity

SELECT 
	COUNT(*) AS total_rows,
	COUNT(customer_id) AS count_customer_id,
	COUNT(*) FILTER (WHERE price = 0) AS count_zero_price
FROM online_retail_dedup
WHERE invoice NOT LIKE 'C%' AND quantity < 0;

-- Result:
--   3,393 rows
--   none of them has customer_id
--   all of them have price = 0
-- Since price is 0, these rows do not affect revenue,
-- but their negative quantity would distort any analysis of units sold

-- Check the opposite case: cancellations (invoice starts with 'C') with positive quantity

SELECT *
FROM online_retail_dedup
WHERE invoice LIKE 'C%' AND quantity > 0;

-- Result: 1 row, invoice C496350, stock_code 'M' (Manual), quantity 1, price 373.57
-- This is a manual service entry, not a product; it will be handled with other service codes
-- This row explains the difference of 1 between the two ways of counting:
--   (rows with quantity < 0) - (all 'C' rows) = 3,392
--   non-'C' rows with quantity < 0 = 3,393

-- Conclusion:
--   Negative quantity has two different meanings in this dataset:
--   1. Cancellations: invoice starts with 'C' (customer returns and cancelled service entries, see 1.4)
--   2. Inventory adjustments: invoice does not start with 'C', price = 0, no customer
--      (3,393 rows: damages, write-offs, lost stock, stock corrections)
-- Decision: inventory adjustments will be flagged (is_stock_adjustment)
--   and excluded from sales analysis; they do not change revenue (price = 0),
--   but would reduce the number of units sold

-- How many inventory adjustments have no description

SELECT 
	COUNT(*)
FROM online_retail_dedup
WHERE invoice NOT LIKE 'C%' AND quantity < 0 AND description IS NULL;

-- Result: 2,633 rows
--   62% of all missing descriptions (2,633 of 4,275)
--   78% of all inventory adjustments (2,633 of 3,393)
-- Most missing descriptions belong to inventory adjustments, not to real sales,
-- so they will not affect the product analysis
-- The remaining 1,642 missing descriptions need to be checked separately

-- Missing descriptions outside inventory adjustments

WITH missing_description AS (
	SELECT 
		quantity,
		price,
		customer_id
	FROM online_retail_dedup
	WHERE NOT (invoice NOT LIKE 'C%' AND quantity < 0) AND description IS NULL
)

SELECT
	COUNT(*) AS missing_description_count,
	COUNT(*) FILTER(WHERE price = 0) AS zero_price,
	COUNT(*) FILTER(WHERE customer_id IS NULL) AS null_customer_id
FROM missing_description;

-- Result: 1,642 rows, all with price = 0 and no customer_id
--
-- Conclusion on missing descriptions:
--   all 4,275 rows without description have price = 0 and no customer
--   (2,633 inventory adjustments + 1,642 other zero-price rows)
--   no real sale has a missing description,
--   so missing descriptions do not affect revenue or product analysis

-- Rows with zero price: total, positive quantity, missing customer

SELECT
	COUNT(*) AS zero_price_count,
	COUNT(*) FILTER(WHERE quantity > 0) AS positive_qty,
	COUNT(*) FILTER(WHERE customer_id IS NULL) AS null_customer_id
FROM online_retail_dedup
WHERE price = 0;

-- Result:
--   6,023 rows with price = 0
--   3,393 with negative quantity: exactly the inventory adjustments found above (control check passed)
--   2,630 with positive quantity
--   5,953 without customer_id, only 70 rows have a customer

-- Zero-price rows with a customer (70 rows)

SELECT
	invoice,
    stock_code,
    description,
    quantity,
    invoice_date,
    price,
    customer_id,
    country
FROM online_retail_dedup
WHERE price = 0 AND customer_id IS NOT NULL;

-- Result:
--   service entries: M (Manual) - 7 rows, TEST001 (test product) - 2 rows, PADS - 1 row
--   about 60 rows are regular products shipped to customers for free
--   (most likely gifts, samples or bonuses; a pricing error is also possible)
--   one outlier: invoice 578841, 12,540 units of paper stickers at price 0
--
-- Conclusion on zero prices:
--   zero-price rows do not affect revenue, but they would distort quantity-based analysis
--   (e.g. top products by quantity)
-- Decision: zero-price rows are flagged; they do not change revenue (amount = 0),
--   but they are excluded from quantity and order analysis


-- Stock codes that do not match the standard product format (5 digits + optional letters)
-- Note: MIN(description) shows only one description per code (the first alphabetically)

SELECT 
	stock_code, 
	MIN(description) AS descr,
    COUNT(*) AS rows,
	SUM(quantity*price) AS amount
FROM online_retail_dedup
WHERE stock_code !~ '^[0-9]{5}[A-Za-z]*$'
GROUP BY stock_code
ORDER BY rows DESC;

-- Result: 63 codes
--   Real products with a non-standard code (kept):
--     DCGS... (Dotcom gift shop products), SP1002, PADS,
--     "47503J " (standard code with a trailing space, fixed by TRIM)
--   Service codes (flagged as non-product):
--     shipping: POST, DOT, C2, C3
--     manual adjustments and bad debt: M, m, ADJUST, ADJUST2, B
--     fees and commissions: AMAZONFEE, BANK CHARGES, CRUK
--     discounts and samples: D, S
--     test entries: TEST001, TEST002
--     gift vouchers: gift_0001_*, GIFT
--
-- Definition: in this project revenue means revenue from product sales only;
-- shipping, fees, discounts and adjustments are excluded

-- Revenue impact of service codes
-- Note: gift vouchers need LIKE 'gift_0001_%', because IN compares exact values only

WITH revenue_service_rows AS (
	SELECT 
		SUM(price*quantity) AS service_revenue,
		SUM(price * quantity) FILTER (WHERE price * quantity > 0) AS service_positive,
		SUM(price * quantity) FILTER (WHERE price * quantity < 0) AS service_negative,
		COUNT(*) AS count_service_rows
	FROM online_retail_dedup
	WHERE stock_code IN ('POST', 'DOT', 'C2', 'C3', 'M', 'm', 'ADJUST', 'ADJUST2', 'B', 'AMAZONFEE',
						'BANK CHARGES', 'CRUK', 'D', 'S', 'TEST001', 'TEST002', 'GIFT')
						 OR stock_code LIKE 'gift_0001_%'
),

revenue_full_rows AS (
	SELECT
		SUM(price*quantity) AS full_revenue
	FROM online_retail_dedup
)

SELECT
	service_revenue,
	service_positive,
	service_negative,
	count_service_rows,
	full_revenue,
	(full_revenue - service_revenue) AS rev_without_service,
	ROUND(100* service_revenue / full_revenue, 2) AS service_revenue_pct
FROM revenue_service_rows
CROSS JOIN revenue_full_rows;

-- Result:
--   service rows: 5,813
--   positive service amounts: +833,161.03 (mostly shipping)
--   negative service amounts: -904,660.43 (fees, adjustments, bad debt, discounts)
--   net service revenue: -71,499.40 (-0.38% of full revenue)
--   full revenue (online_retail_dedup): 18,908,540.49
--   (= raw revenue 19,287,250.57 - overlap copies 378,710.08, control check passed)
--   revenue without service codes: 18,980,039.89
--
-- Conclusion: the net effect is small only because positive and negative amounts cancel each other;
-- each of them is much larger than the net effect, so service rows must be excluded from sales analysis.

-- Check whether 85123a and 85123A are the same product

SELECT
    invoice,
    invoice_date,
	stock_code,
	description,
    quantity,
    price
FROM online_retail_dedup
WHERE (stock_code = '85123a' OR stock_code = '85123A') AND invoice_date > '2010-06-01'
LIMIT 100;

-- Result: same description and the same prices (2.95, 2.55, 5.91),
-- so this is one product with two code spellings

-- How many stock codes are split by letter case or extra spaces

SELECT
	COUNT(DISTINCT stock_code) AS unique_codes,
	COUNT(DISTINCT UPPER(TRIM(stock_code))) AS after_normalization
FROM online_retail_dedup;

-- Result: 5,305 distinct codes as they are, 5,131 after UPPER(TRIM(stock_code))
-- 174 codes are duplicates of other codes written differently
-- Decision: stock codes will be normalised with UPPER(TRIM(stock_code)) in the clean table,
-- otherwise one product would be split into several rows in the product analysis.

--- 1.3 Clean table

-- Check that all customer_id values are whole numbers before converting to INTEGER
-- (in the source file IDs look like 13085.0, so raw keeps them as NUMERIC)
-- Rows with NULL customer_id are not counted here

SELECT COUNT(*)
FROM online_retail_dedup
WHERE customer_id <> TRUNC(customer_id);

-- Result: 0 rows with a fractional part
-- customer_id can be safely converted to INTEGER in the clean table

-- Check for cancellations written with a lowercase 'c' (the dataset description mentions 'c')

SELECT COUNT(*)
FROM online_retail_dedup
WHERE invoice LIKE 'c%';

-- Result: 0 rows, all cancellations start with uppercase 'C', so LIKE 'C%' is enough

-- Clean table: online_retail_clean (built from online_retail_dedup in one query)
-- Changes:
--   stock_code normalised with UPPER(TRIM(...)), description trimmed,
--   customer_id converted to INTEGER (all values checked to be whole numbers)
--   line_amount = price * quantity for each row (not yet "revenue": filter by flags first)
-- Flags (rows are not deleted, analysis sections filter by flags):
--   is_possible_dup     - background duplicates (extra copies only)
--   is_cancellation     - invoice starts with 'C'
--   is_stock_adjustment - negative quantity outside cancellations (write-offs, corrections)
--   is_zero_price       - price = 0
--   is_service          - non-product codes (shipping, fees, adjustments, discounts, tests, vouchers)
--   has_customer        - customer_id is known
-- Flags can overlap (e.g. all stock adjustments also have zero price)

DROP TABLE IF EXISTS online_retail_clean;

CREATE TABLE online_retail_clean AS
SELECT
    invoice,
    UPPER(TRIM(stock_code)) AS stock_code,
    TRIM(description) AS description,
    quantity,
    invoice_date,
    price,
    customer_id::INTEGER AS customer_id,
    country,
    is_possible_dup,
    (invoice LIKE 'C%') AS is_cancellation,
    (invoice NOT LIKE 'C%' AND quantity < 0) AS is_stock_adjustment,
    (price = 0) AS is_zero_price,
    (UPPER(TRIM(stock_code)) IN ('POST', 'DOT', 'C2', 'C3', 'M', 'ADJUST', 'ADJUST2', 'B', 'AMAZONFEE',
                             'BANK CHARGES', 'CRUK', 'D', 'S', 'TEST001', 'TEST002', 'GIFT')
 								OR UPPER(TRIM(stock_code)) LIKE 'GIFT_0001_%') AS is_service,
    (customer_id IS NOT NULL) AS has_customer,
	(price * quantity) AS line_amount
FROM online_retail_dedup;

-- Control check of the clean table

SELECT
	COUNT(*) AS total_rows,
	COUNT(*) FILTER (WHERE is_possible_dup) AS is_possible_dup,
	COUNT(*) FILTER (WHERE is_cancellation) AS is_cancellation,
	COUNT(*) FILTER (WHERE is_stock_adjustment) AS is_stock_adjustment,
	COUNT(*) FILTER (WHERE is_zero_price) AS is_zero_price,
	COUNT(*) FILTER (WHERE is_service) AS is_service,
	COUNT(*) FILTER (WHERE has_customer) AS has_customer,
	COUNT(DISTINCT stock_code) AS distinct_codes,
	SUM(line_amount) AS total_amount
FROM online_retail_clean;

-- Result: all numbers match the data profile
--   total rows: 1,044,527 | is_possible_dup: 11,491 | is_cancellation: 19,165
--   is_stock_adjustment: 3,393 | is_zero_price: 6,023 | is_service: 5,813
--   has_customer: 809,241 | distinct stock codes: 5,131
--   total line_amount: 18,908,540.49 (same as SUM(price * quantity) in online_retail_dedup)

--- 1.4 Cancellations

-- Cancellations split into product returns and service cancellations
-- ROLLUP adds a total row; COALESCE labels it 'total'

WITH cancels AS (
	SELECT
		CASE WHEN is_service THEN 'service' ELSE 'product' END AS cancel_type,
		invoice,
		has_customer,
		line_amount
	FROM online_retail_clean
	WHERE is_cancellation
)

SELECT
	COALESCE(cancel_type, 'total') AS cancel_type,
	COUNT(*) AS row_count,
	COUNT(DISTINCT invoice) AS invoice_count,
	SUM(line_amount) AS amount,
	ROUND(100.0 * SUM(line_amount) / (SELECT SUM(line_amount) FROM cancels), 2) AS amount_pct,
	COUNT(*) FILTER (WHERE has_customer) AS rows_with_cust,                                   
 	ROUND(100.0 * COUNT(*) FILTER (WHERE has_customer) / COUNT(*), 2) AS rows_with_cust_pct,
	SUM(line_amount) FILTER (WHERE has_customer) AS amount_with_cust,                    
	ROUND(100.0 * SUM(line_amount) FILTER (WHERE has_customer) / SUM(line_amount), 2) AS amount_with_cust_pct
FROM cancels
GROUP BY ROLLUP (cancel_type)
ORDER BY cancel_type;

-- Result:
--   product: 17,974 rows, 7,406 invoices, -719,692.94 (49.12% of the cancelled amount)
--   		with a customer: 17,642 rows (98.15%), -713,046.25 (99.08% of the amount)
--   service:  1,191 rows, 1,024 invoices, -745,610.72 (50.88% of the cancelled amount)
--   total:   19,165 rows, 8,292 invoices, -1,465,303.66
--   rows and amounts add up (control check passed);
--   invoices do not add up (8,430 vs 8,292): 138 invoices contain both product and service lines
--
-- Conclusion:
--   service lines are only 6% of cancellation rows, but more than half of the cancelled amount
--   (cancelled fees, manual adjustments, bad debt)
--   counting all 'C' invoices as product returns would double the returned amount
--   99% of the product return amount has a known customer,
--   so returns can be reliably analysed by customer

-- Product sales, product returns and return rate
-- Sales: product lines from sales invoices (NOT is_cancellation AND NOT is_service)
-- Returns: product lines from cancellations (is_cancellation AND NOT is_service)
-- Return rate is calculated from gross product sales (before returns)

WITH metrics AS (
	SELECT
		SUM(line_amount) FILTER (WHERE NOT is_cancellation AND NOT is_service) AS product_sales,
		SUM(line_amount) FILTER (WHERE is_cancellation AND NOT is_service) AS product_returns
	FROM online_retail_clean
)

SELECT
	product_sales,
	product_returns,
	(product_sales + product_returns) AS net_revenue,
	ROUND(100 * ABS(product_returns) / product_sales, 2) AS product_returns_pct
FROM metrics;

-- Result:
--   product sales (gross): 19,699,732.83
--   product returns: -719,692.94
--   net product revenue: 18,980,039.89
--   (same as "revenue without service codes" in section 1.2, control check passed)
--   return rate: 3.65% of product sales
--
-- Net revenue works at customer, product, country and month level,
-- because sales and returns fall into the same group and cancel each other out
-- At order level it may not work: cancellations have their own invoice numbers ('C...'),
-- so a return is not linked to the original order in the data
-- Next step: match product returns to the original sales

-- Match product returns to the original sales
-- A pair: same customer, same stock_code, opposite quantity, same price,
-- and the return is not earlier than the sale
-- Top 10 pairs by amount

WITH sales AS (
	SELECT
		invoice,
		customer_id,
		stock_code,
		quantity,
		price,
		invoice_date
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND has_customer AND quantity > 0
),

returns AS (
    SELECT
		invoice,
		customer_id,
		stock_code,
		quantity,
		price,
		invoice_date
	FROM online_retail_clean
	WHERE is_cancellation AND NOT is_service AND has_customer
)

SELECT
	s.invoice AS s_invoice,
	r.invoice AS r_invoice,
	r.customer_id,
	r.stock_code,
	s.quantity AS s_quantity,
	r.quantity AS r_quantity,
	r.price,
	r.price * s.quantity AS pair_amount,
	s.invoice_date AS s_invoice_date,
	r.invoice_date AS r_invoice_date
FROM returns r
JOIN sales s
	ON r.customer_id = s.customer_id AND
		r.stock_code = s.stock_code AND
		r.quantity = -s.quantity AND
		r.price = s.price AND
		r.invoice_date >= s.invoice_date
ORDER BY pair_amount DESC
LIMIT 10;

-- Result:
--   two pairs are far larger than all others:
--     581483 -> C581484, customer 16446, 80,995 units, 168,469.60, returned 12 minutes later
--     541431 -> C541433, customer 12346, 74,215 units, 77,183.60, returned 16 minutes later
--   together about one third of all product returns; the third pair is only 6,539.40
--   such quick full cancellations look like order entry errors, not real customer returns
--   other pairs are smaller, some are real returns weeks later (e.g. C550456, customer 15749)

-- How many product returns have a matching original sale
-- EXISTS counts each return only once, even if several sales match

WITH sales AS (
	SELECT
		invoice,
		customer_id,
		stock_code,
		quantity,
		price,
		invoice_date
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND has_customer AND quantity > 0
),

returns AS (
    SELECT
		invoice,
		customer_id,
		stock_code,
		quantity,
		price,
		invoice_date
	FROM online_retail_clean
	WHERE is_cancellation AND NOT is_service AND has_customer
)

SELECT
    COUNT(*) AS matched_returns,
    SUM(price * quantity) AS matched_amount
FROM returns r
WHERE EXISTS (
    SELECT 1
    FROM sales s
    WHERE r.customer_id = s.customer_id AND
			r.stock_code = s.stock_code AND
			r.quantity = -s.quantity AND
			r.price = s.price AND
			r.invoice_date >= s.invoice_date
);

-- Result:
--   6,140 of 17,642 product returns with a customer have a matching sale (about 35% of rows)
--   their amount: -550,815.86, about 77% of the product return amount with a customer (-713,046.25)
-- Large returns are usually exact mirrors of a sale; smaller returns are often partial
-- or have a different price, so they are not matched by the strict conditions
-- Some returns may refer to sales before 2009-12-01, which are not in the dataset

-- Fully cancelled orders (order entry errors)
-- Purpose: find orders that were fully cancelled soon after they were placed
-- Method:
--   invoice totals are calculated from product lines only
--   (no service codes, zero prices or stock adjustments), orders with a customer only
--   a pair: same customer, cancellation total = -order total, cancellation after the order
--   one-to-one matching: each order keeps its earliest cancellation,
--   then each cancellation keeps its latest order
--   (invoice number is a second sort key, so the result does not depend on ties in dates)

-- One-to-one pairs of orders and full cancellations (all time gaps), for a visual check

WITH invoice_amount AS (
	SELECT
		invoice,
		MIN(invoice_date) AS invoice_date,
		SUM(line_amount) AS invoice_amount,
		customer_id,
		is_cancellation
	FROM online_retail_clean
	WHERE NOT is_stock_adjustment AND NOT is_service AND NOT is_zero_price AND has_customer
	GROUP BY invoice, customer_id, is_cancellation
),

pairs_order_canc AS (
	SELECT
		o.invoice AS invoice_order,
		c.invoice AS invoice_canc,
		o.invoice_date AS date_order,
		c.invoice_date AS date_canc,
		c.invoice_date - o.invoice_date AS diff_date,
		o.invoice_amount AS amount_order,
		c.invoice_amount AS amount_canc,
		o.customer_id
	FROM invoice_amount o
	JOIN invoice_amount c
		ON o.invoice_amount = -c.invoice_amount AND o.customer_id = c.customer_id AND c.is_cancellation AND
			o.invoice_date < c.invoice_date
),

for_unique_invoice_order AS (
	SELECT
		invoice_order,
		ROW_NUMBER() OVER(PARTITION BY invoice_order ORDER BY date_canc, invoice_canc) AS num_invoice_order,
		invoice_canc,
		date_order,
		date_canc,
		diff_date,
		amount_order,
		amount_canc,
		customer_id
	FROM pairs_order_canc
),

unique_invoice_order AS (
	SELECT
		invoice_order,
		invoice_canc,
		ROW_NUMBER() OVER(PARTITION BY invoice_canc ORDER BY date_order DESC, invoice_order DESC) AS num_invoice_canc,
		date_order,
		date_canc,
		diff_date,
		amount_order,
		amount_canc,
		customer_id
	FROM for_unique_invoice_order
	WHERE num_invoice_order = 1
)

SELECT
	invoice_order,
	invoice_canc,
	date_order,
	date_canc,
	diff_date,
	amount_order,
	amount_canc,
	customer_id
FROM unique_invoice_order
WHERE num_invoice_canc = 1
ORDER BY amount_order DESC;

-- Result:
--   the largest pairs are cancelled within minutes:
--     581483 -> C581484 (12 minutes), 541431 -> C541433 (16 minutes)
--   pairs with long gaps (weeks or months) mostly have small amounts
--   next step: group the pairs by the time gap

-- Pairs are grouped by the time between the order and the cancellation
	
WITH invoice_amount AS (
	SELECT
		invoice,
		MIN(invoice_date) AS invoice_date,
		SUM(line_amount) AS invoice_amount,
		customer_id,
		is_cancellation
	FROM online_retail_clean
	WHERE NOT is_stock_adjustment AND NOT is_service AND NOT is_zero_price AND has_customer
	GROUP BY invoice, customer_id, is_cancellation
),

pairs_order_canc AS (
	SELECT
		o.invoice AS invoice_order,
		c.invoice AS invoice_canc,
		o.invoice_date AS date_order,
		c.invoice_date AS date_canc,
		c.invoice_date - o.invoice_date AS diff_date,
		o.invoice_amount AS amount_order,
		c.invoice_amount AS amount_canc,
		o.customer_id,
		CASE
			WHEN c.invoice_date - o.invoice_date < INTERVAL '1 hour' THEN '1: < 1 hour'
			WHEN c.invoice_date - o.invoice_date < INTERVAL '1 day'  THEN '2: 1-24 hours'
			WHEN c.invoice_date - o.invoice_date < INTERVAL '7 day'  THEN '3: 1-7 days'
			WHEN c.invoice_date - o.invoice_date < INTERVAL '30 day'  THEN '4: 7-30 days'
			WHEN c.invoice_date - o.invoice_date < INTERVAL '90 day'  THEN '5: 30-90 days'
			ELSE '6: more than 90 days'
		END AS diff_date_group
	FROM invoice_amount o
	JOIN invoice_amount c
		ON o.invoice_amount = -c.invoice_amount AND o.customer_id = c.customer_id AND c.is_cancellation AND
			o.invoice_date < c.invoice_date
),

for_unique_invoice_order AS (
	SELECT
		invoice_order,
		ROW_NUMBER() OVER(PARTITION BY invoice_order ORDER BY date_canc, invoice_canc) AS num_invoice_order,
		invoice_canc,
		date_order,
		date_canc,
		diff_date_group,
		amount_order
	FROM pairs_order_canc
),

unique_invoice_order AS (
	SELECT
		invoice_order,
		invoice_canc,
		ROW_NUMBER() OVER(PARTITION BY invoice_canc ORDER BY date_order DESC, invoice_order DESC) AS num_invoice_canc,
		date_order,
		date_canc,
		diff_date_group,
		amount_order
	FROM for_unique_invoice_order
	WHERE num_invoice_order = 1
),

unique_invoice_canc AS (
	SELECT
		invoice_order,
		invoice_canc,
		date_order,
		date_canc,
		diff_date_group,
		amount_order
	FROM unique_invoice_order
	WHERE num_invoice_canc = 1
),

count_amount_by_group AS (
	SELECT
		diff_date_group,
		COUNT(*) AS count_invoices,
		ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS count_pct,
		SUM(amount_order) AS amount_invoices,
		ROUND(100.0 * SUM(amount_order) / SUM(SUM(amount_order)) OVER (), 2) AS amount_pct
	FROM unique_invoice_canc
	GROUP BY diff_date_group
)

SELECT
	diff_date_group,
	count_invoices,
	count_pct,
	ROUND(100.0 * SUM(count_invoices) OVER (ORDER BY diff_date_group)
            / SUM(count_invoices) OVER (), 2) AS cum_count_pct,
	amount_invoices,
	amount_pct,
	ROUND(100.0 * SUM(amount_invoices) OVER (ORDER BY diff_date_group)
            / SUM(amount_invoices) OVER (), 2) AS cum_amount_pct
FROM count_amount_by_group
ORDER BY diff_date_group;

-- Result:
--   < 1 hour:      81 pairs (30.68%), 74.26% of the amount
--   1-24 hours:    26 pairs (9.85%),   8.06% of the amount
--   within 24 hours in total: 40.53% of pairs, 82.31% of the amount
--   after 1 day: pairs are spread over weeks and months, mostly with small amounts
--
-- Conclusion:
--   large orders are cancelled within minutes or hours: most likely order entry errors,
--     the customer did not really buy anything (interpretation)
--   later pairs are most likely real returns of a whole order after delivery
--   (the order was real) or random matches of equal amounts
--   note: groups have different widths, so the counts are not compared directly;
--   the decision is based on the meaning and on the share of the amount
--
-- Decision:
--   orders fully cancelled within 24 hours are flagged as cancelled orders (is_cancelled_order)
--   they are excluded from order and customer counts
--   revenue is not changed: the order and its cancellation cancel each other out
--
-- Limitations:
--   only full cancellations are found (the whole invoice amount must match)
--   orders without a customer cannot be checked
--   one-to-one matching may miss a pair when a customer has several orders
--   and cancellations with the same amount (e.g. customer 15473)

-- Orders fully cancelled within 24 hours (the same matching, with the time window in the JOIN)

WITH invoice_amount AS (
	SELECT
		invoice,
		MIN(invoice_date) AS invoice_date,
		SUM(line_amount) AS invoice_amount,
		customer_id,
		is_cancellation
	FROM online_retail_clean
	WHERE NOT is_stock_adjustment AND NOT is_service AND NOT is_zero_price AND has_customer
	GROUP BY invoice, customer_id, is_cancellation
),

pairs_order_canc AS (
	SELECT
		o.invoice AS invoice_order,
		c.invoice AS invoice_canc,
		o.invoice_date AS date_order,
		c.invoice_date AS date_canc,
		c.invoice_date - o.invoice_date AS diff_date,
		o.invoice_amount AS amount_order,
		c.invoice_amount AS amount_canc,
		o.customer_id
	FROM invoice_amount o
	JOIN invoice_amount c
		ON o.invoice_amount = -c.invoice_amount AND o.customer_id = c.customer_id AND c.is_cancellation AND
			o.invoice_date < c.invoice_date AND c.invoice_date - o.invoice_date < INTERVAL '1 day'
),

for_unique_invoice_order AS (
	SELECT
		invoice_order,
		ROW_NUMBER() OVER(PARTITION BY invoice_order ORDER BY date_canc, invoice_canc) AS num_invoice_order,
		invoice_canc,
		date_order,
		date_canc,
		diff_date,
		amount_order,
		amount_canc,
		customer_id
	FROM pairs_order_canc
),

unique_invoice_order AS (
	SELECT
		invoice_order,
		invoice_canc,
		ROW_NUMBER() OVER(PARTITION BY invoice_canc ORDER BY date_order DESC, invoice_order DESC) AS num_invoice_canc,
		date_order,
		date_canc,
		diff_date,
		amount_order,
		amount_canc,
		customer_id
	FROM for_unique_invoice_order
	WHERE num_invoice_order = 1
)

SELECT
	COUNT(*) AS count_orders,
	SUM(amount_order) AS amount_orders
FROM unique_invoice_order
WHERE num_invoice_canc = 1;

-- Result: 107 orders, 327,153.30
-- Control check: equals the first two groups of the distribution above
--   (81 + 26 orders, 295,135.51 + 32,017.79), so the window gives the same result
--   whether it is applied before or after the one-to-one matching

-- Flag: orders fully cancelled within 24 hours (order entry errors)
-- The flag is set on all rows of these invoices (it describes the whole order)
-- IF NOT EXISTS allows running this block again without rebuilding the table

ALTER TABLE online_retail_clean
ADD COLUMN IF NOT EXISTS is_cancelled_order BOOLEAN DEFAULT FALSE;

WITH invoice_amount AS (
	SELECT
		invoice,
		MIN(invoice_date) AS invoice_date,
		SUM(line_amount) AS invoice_amount,
		customer_id,
		is_cancellation
	FROM online_retail_clean
	WHERE NOT is_stock_adjustment AND NOT is_service AND NOT is_zero_price AND has_customer
	GROUP BY invoice, customer_id, is_cancellation
),

pairs_order_canc AS (
	SELECT
		o.invoice AS invoice_order,
		c.invoice AS invoice_canc,
		o.invoice_date AS date_order,
		c.invoice_date AS date_canc,
		c.invoice_date - o.invoice_date AS diff_date,
		o.invoice_amount AS amount_order,
		c.invoice_amount AS amount_canc,
		o.customer_id
	FROM invoice_amount o
	JOIN invoice_amount c
		ON o.invoice_amount = -c.invoice_amount AND o.customer_id = c.customer_id AND c.is_cancellation AND
			o.invoice_date < c.invoice_date AND c.invoice_date - o.invoice_date < INTERVAL '1 day'
),

for_unique_invoice_order AS (
	SELECT
		invoice_order,
		ROW_NUMBER() OVER(PARTITION BY invoice_order ORDER BY date_canc, invoice_canc) AS num_invoice_order,
		invoice_canc,
		date_order,
		date_canc,
		diff_date,
		amount_order,
		amount_canc,
		customer_id
	FROM pairs_order_canc
),

unique_invoice_order AS (
	SELECT
		invoice_order,
		invoice_canc,
		ROW_NUMBER() OVER(PARTITION BY invoice_canc ORDER BY date_order DESC, invoice_order DESC) AS num_invoice_canc,
		date_order,
		date_canc,
		diff_date,
		amount_order,
		amount_canc,
		customer_id
	FROM for_unique_invoice_order
	WHERE num_invoice_order = 1
)

UPDATE online_retail_clean
SET is_cancelled_order = TRUE
WHERE invoice IN (
	SELECT invoice_order
	FROM unique_invoice_order
	WHERE num_invoice_canc = 1
);

-- Control check of the flag

SELECT
	COUNT(DISTINCT invoice) AS count_cancelled_orders,
	SUM(line_amount) AS amount_cancelled_orders,
	SUM(line_amount) FILTER (WHERE NOT is_service) AS amount_products,
	SUM(line_amount) FILTER (WHERE is_service) AS amount_service
FROM online_retail_clean
WHERE is_cancelled_order;

-- Result:
--   107 invoices are flagged (control check passed, same as the query above)
--   amount of product lines: 327,153.30 (same as in the matching, control check passed)
--   amount of service lines: 122.70 (e.g. postage in these orders;
--   service lines were excluded from the matching, but the flag covers the whole invoice)
--   total amount of flagged invoices: 327,276.00

-- Orders before and after excluding fully cancelled orders

SELECT
	COUNT(DISTINCT invoice) FILTER (WHERE  NOT is_cancellation AND NOT is_service AND 
										NOT is_stock_adjustment AND NOT is_zero_price) AS count_invoices,
	COUNT(DISTINCT invoice) FILTER (WHERE  NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order) AS count_invoices_without_canc,
	COUNT(DISTINCT invoice) FILTER (WHERE  NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND is_cancelled_order) AS count_invoices_canc
FROM online_retail_clean;

-- Result:
--   orders with a sale (see 1.6): 39,516
--   orders without fully cancelled orders: 39,409
--   fully cancelled orders: 107 (39,409 + 107 = 39,516, control check passed)


-- Conclusion on cancellations:
--   service cancellations are excluded together with other service codes (is_service)
--   product returns: 3.65% of product sales; 77% of their amount matches an original sale
--   107 orders (327,153.30 in product lines) were fully cancelled within 24 hours:
--   most likely order entry errors, not real purchases (interpretation)
--
-- Decision:
--   revenue in all analysis sections is net: product sales + product returns, service codes excluded
--   this works at customer, product, country and month level;
--   fully cancelled orders do not change revenue (the order and its cancellation cancel each other out)
--   fully cancelled orders are flagged (is_cancelled_order) and excluded from order and customer counts


--- 1.5 Date checks

-- Sales by day of week (clean table)
-- DOW: 0 = Sunday, 6 = Saturday
-- revenue = net product revenue (service codes excluded)

SELECT
	EXTRACT(DOW FROM invoice_date) AS dow,
	TO_CHAR(invoice_date, 'Dy') AS day_name,
	COUNT(*) AS rows,
	COUNT(DISTINCT invoice) AS invoices,
	SUM(line_amount) FILTER (WHERE NOT is_service) AS revenue,
	ROUND(100 * SUM(line_amount) FILTER (WHERE NOT is_service) / 
							(
							SELECT
								SUM(line_amount) FILTER (WHERE NOT is_service)
							FROM online_retail_clean
							),2) AS revenue_pct
FROM online_retail_clean
GROUP BY dow, day_name
ORDER BY dow;

-- Result:
--   Sunday to Friday: regular trading days, 9.4% - 20.6% of revenue each
--   Thursday is the strongest day (20.63%), Sunday the weakest working day (9.40%)
--   Saturday: only 402 rows, 32 invoices, 9,803.05 (0.05% of revenue)
--   total revenue: 18,980,039.89 (matches net product revenue in 1.4, control check passed)
-- The company does not trade on Saturdays, with rare exceptions (checked below)

-- Saturday rows in detail

SELECT *
FROM online_retail_clean
WHERE EXTRACT(DOW FROM invoice_date) = 6;

-- Result: all 402 Saturday rows are from one day, 2009-12-05 (the first week of the dataset)
--   32 invoices, no cancellations, customers from the United Kingdom and Cyprus
-- Conclusion: the company does not trade on Saturdays;
-- 2009-12-05 is the only exception in the whole period

-- Saturday rows in the raw table
-- Purpose: check that cleaning did not remove or add Saturday data

SELECT
	COUNT(*) AS saturday_rows,
	COUNT(DISTINCT DATE(invoice_date)) AS saturday_days,
	MIN(DATE(invoice_date)) AS first_saturday,
	MAX(DATE(invoice_date)) AS last_saturday
FROM online_retail_raw
WHERE EXTRACT(DOW FROM invoice_date) = 6;

-- Result: 402 rows, 1 day (2009-12-05), the same as in the clean table
-- Cleaning did not change Saturday data;
-- 2010-12-04 (Saturday) is missing already in the source file


-- Completeness of the last month (December 2011)
-- November 2011 is checked for comparison

SELECT
	MIN(DATE(invoice_date)) AS first_day,
	MAX(DATE(invoice_date)) AS last_day,
	COUNT(DISTINCT DATE(invoice_date)) AS trading_days
FROM online_retail_clean
WHERE invoice_date >= '2011-12-01' AND invoice_date < '2012-01-01';

SELECT
	MIN(DATE(invoice_date)) AS first_day,
	MAX(DATE(invoice_date)) AS last_day,
	COUNT(DISTINCT DATE(invoice_date)) AS trading_days
FROM online_retail_clean
WHERE invoice_date >= '2011-11-01' AND invoice_date < '2011-12-01';

-- Result:
--   December 2011: 2011-12-01 to 2011-12-09, 8 trading days
--   November 2011: 2011-11-01 to 2011-11-30, 26 trading days (30 days minus 4 Saturdays)
-- December 2011 contains only about one third of a normal month
-- Decision: December 2011 is treated as a partial month;
-- it is excluded from monthly trends and seasonality (sections 2 and 6)
-- or shown separately, otherwise it would look like a sharp drop in sales

--- 1.6 Orders check

-- How many invoices are real orders
-- Starting point: invoices without cancellations, service codes and stock adjustments
-- (stock adjustments are already excluded by the decision in 1.2)
-- Each column adds one condition to the previous one:
--   orders with a sale: at least one line with price > 0
--   orders: also not fully cancelled within 24 hours (is_cancelled_order, see 1.4)
--   orders with a customer: also has_customer
-- Note: NOT is_stock_adjustment does not change the numbers (all stock adjustments have price = 0),
-- it is added to make the filter clear

WITH metrics AS (
	SELECT
	COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_service 
									AND NOT is_stock_adjustment) AS invoices_all,
	COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_service 
					AND NOT is_stock_adjustment AND NOT is_zero_price) AS orders_with_sale,
	COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_service 
					AND NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order) AS orders,
	COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment
			AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS orders_with_customer
	FROM online_retail_clean
)

SELECT
	invoices_all,
	orders_with_sale,
	(invoices_all - orders_with_sale) AS invoices_have_no_sale,
	orders,
	(orders_with_sale - orders) AS cancelled_orders,
	ROUND(100.0 * orders_with_sale / invoices_all, 2) AS orders_with_sale_pct,
	ROUND(100.0 * orders / invoices_all, 2) AS orders_pct,
	orders_with_customer,
	ROUND(100.0 * orders_with_customer / orders, 2) AS orders_with_customer_pct,
	(orders - orders_with_customer) AS orders_no_customer
FROM metrics;

-- Result:
--   invoices: 41,358
--   invoices with no sale (only zero-price lines): 1,842
--   orders with a sale: 39,516 (95.55% of invoices)
--   fully cancelled orders: 107
--   orders: 39,409 (95.29% of invoices)
--   orders without a customer: 2,922
--   orders with a customer: 36,487 (92.59% of orders)
--   each step explains the difference to the previous column (control check passed)
--
-- Conclusion:
--   1,842 invoices contain only zero-price lines, so they are not sales
--   (most of them have no customer and no description, see 1.2)
--   107 orders were fully cancelled within 24 hours (most likely order entry errors, see 1.4)
--   if these invoices are counted as orders, the number of orders is too high
--   and the average order value is too low
--   2,922 orders have no customer: they are real sales and stay in revenue and order counts,
--   but they cannot be used in customer analysis
--
-- Decision:
--   an order is an invoice with at least one product line with price > 0
--   that was not fully cancelled within 24 hours
--   (no cancellations, no service codes, no stock adjustments, NOT is_cancelled_order)
--   customer metrics (orders per customer, customers per month) use orders with a customer only

	
--- Summary of section 1

-- Tables:
--   online_retail_raw   - source data as imported (1,067,371 rows)
--   online_retail_dedup - overlap duplicates removed (1,044,527 rows)
--   online_retail_clean - normalised codes, flags and line_amount (1,044,527 rows);
--                         is_cancelled_order is added in 1.4
--
-- Standard filters for the analysis sections:
--   revenue (net):       NOT is_service
--   units sold:          NOT is_service AND NOT is_zero_price AND NOT is_stock_adjustment
--   customer revenue:    NOT is_service AND has_customer
--   customer units:      NOT is_service AND NOT is_zero_price AND NOT is_stock_adjustment AND has_customer
--   orders:              NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment
--                        AND NOT is_zero_price AND NOT is_cancelled_order
--   customer orders:     the orders filter AND has_customer
--   monthly trends:      December 2011 is partial (8 trading days), excluded or shown separately
--   active customer (month): at least one order in the month (customer orders filter)

--
-- Key numbers:
--   net product revenue: 18,980,039.89
--   product return rate: 3.65%
--   rows without customer: 22.53%
--   orders: 39,409 (after excluding 107 fully cancelled orders), 92.59% with a customer
 