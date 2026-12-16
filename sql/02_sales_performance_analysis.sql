-- ==========================================
-- Sales Performance Analysis
-- ==========================================

-- 2. Overall Sales Performance

--- Analysis period

-- December 2011 is a partial month (8 trading days, see 1.5), so it is excluded from section 2
-- Analysis period: 2009-12-01 to 2011-11-30 (24 full months)
-- This query gives the control numbers for the analysis period
-- Each total is calculated separately (without a date condition) to check
-- that the date boundaries do not lose or double-count any rows
-- Orders use the orders filter from section 1 (fully cancelled orders excluded, see 1.4)

SELECT
	ROUND(SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2011-12-01'),2) AS revenue_before_12_2011,
	ROUND(SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2011-12-01'),2) AS revenue_12_2011,
	ROUND(SUM(line_amount) FILTER(WHERE NOT is_service),2) AS total_revenue,
	COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment AND
		NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01') AS orders_before_12_2011,
	COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment AND
		NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2011-12-01') AS orders_12_2011,
	COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment AND
									NOT is_cancelled_order AND NOT is_zero_price) AS total_orders
FROM online_retail_clean;

-- Result:
--   revenue: 18,538,673.38 (analysis period) + 441,366.51 (December 2011) = 18,980,039.89
--   orders:  38,595 (analysis period) + 814 (December 2011) = 39,409
--   both totals match section 1 (control check passed)
--
-- Control numbers for section 2:
--   revenue: 18,538,673.38
--   orders: 38,595
--   the sum of monthly revenue and orders in 2.1 must match these numbers
--
-- Note: active customers cannot be checked this way
--   one customer can buy in several months and is counted in each of them,
--   so the sum of monthly customers is larger than the number of unique customers

--- 2.1 Monthly Performance

-- Monthly net revenue, orders, average order value and active customers (analysis period)
-- net revenue: product sales minus returns, service codes excluded (see 1.4)

-- orders_amount: total amount of orders (orders filter, before returns)
-- AOV (average order value) = orders_amount / orders (both use the orders filter);
-- net revenue is not used for AOV, because returns are not orders
-- and may refer to orders of other months

SELECT
	COALESCE(TO_CHAR(invoice_date, 'YYYY-MM'), 'Total') AS month,
	ROUND(SUM(line_amount) FILTER(WHERE NOT is_service),2) AS net_monthly_revenue,
	ROUND(SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
								AND NOT is_zero_price AND NOT is_cancelled_order),2) AS orders_amount,
	COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
									AND NOT is_zero_price AND NOT is_cancelled_order) AS monthly_orders,
	ROUND(SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
								AND NOT is_zero_price AND NOT is_cancelled_order) / 
				COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
									AND NOT is_zero_price AND NOT is_cancelled_order),2) AS aov,
	COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS monthly_customers
FROM online_retail_clean
WHERE invoice_date < '2011-12-01'
GROUP BY ROLLUP(TO_CHAR(invoice_date, 'YYYY-MM'))
ORDER BY month;

-- Result:
--   24 months, as expected (2009-12 to 2011-11)
--   total revenue: 18,538,673.38, total orders: 38,595
--   (both match the control numbers in Analysis period, control check passed)
--   unique active customers in the whole period: 5,823
--   (smaller than the sum of monthly customers: one customer can be active in several months)
--   monthly active customers match the sensitivity check below (control check passed)
--   total amount of orders: 18,925,637.22, AOV for the whole period: 490.37
--   (AOV in the Total row = total amount / total orders, not an average of monthly AOV)
--
-- Conclusion:
--   November is the strongest month in both years (1,400,559.24 in 2010, 1,432,734.99 in 2011)
--   February is weak in both years (527,160.30 and 500,510.33);
--   April 2011 is the weakest month of the whole period (482,901.21)
--   the seasonal pattern repeats in both years:
--     - a drop from December to February after the autumn peak
--     - a flat level from March to August (about 600,000 - 750,000 per month, except April 2011)
--     - a sharp growth from September to November
--   revenue, orders and customers follow the same seasonal pattern,
--   but not always in the same proportion: e.g. from 2010-01 to 2010-02 revenue fell
--   (606,385.18 -> 527,160.30) while orders grew (1,047 -> 1,184),
--   because the average order value dropped (586.17 -> 455.53)

-- Sensitivity check: definition of an active customer
-- Definition used: at least one order in the month (customer orders filter, see summary of section 1)
-- Alternative: at least one order AND net revenue > 0 in the month
-- Step 1: revenue and number of orders for each customer in each month
-- Step 2: count customers by each definition and compare

WITH metrics AS (
	SELECT
		TO_CHAR(invoice_date, 'YYYY-MM') AS month,
		customer_id,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
									AND NOT is_zero_price AND NOT is_cancelled_order) AS monthly_orders,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND has_customer
	GROUP BY TO_CHAR(invoice_date, 'YYYY-MM'), customer_id
),

count_by_metrics AS (
	SELECT
		month,
		COUNT(*) FILTER(WHERE monthly_orders > 0) AS count_by_orders,
		COUNT(*) FILTER(WHERE monthly_orders > 0 AND revenue > 0) AS count_by_positive_revenue
	FROM metrics
	GROUP BY month
)

SELECT
	month,
	count_by_orders,
	count_by_positive_revenue,
	(count_by_orders - count_by_positive_revenue) AS diff_count,
	ROUND(100.0 * (count_by_orders - count_by_positive_revenue) / count_by_orders,2) AS diff_pct
FROM count_by_metrics
ORDER BY month;

-- Result:
--   customers by the definition used (count_by_orders) match monthly_customers in 2.1
--   (control check passed)
--   the difference between the two definitions is 1 to 9 customers per month (0.13% - 0.95%)
--
-- Conclusion:
--   customers who placed only a fully cancelled order are already excluded
--   by the orders filter (is_cancelled_order, see 1.4)
--   the remaining difference: customers who bought in the month
--   but returned more than they bought (e.g. returns of earlier purchases)
--   they really bought something in the month, so they are counted as active
--
-- Decision: the extra condition net revenue > 0 is not used

--- 2.2 Revenue Trend

-- Month-over-month (MoM) growth of net revenue
-- MoM growth % = (current month revenue - previous month revenue) / previous month revenue * 100
-- LAG() takes the revenue of the previous row (previous month)
-- percentages are calculated from unrounded values; only the output is rounded

WITH net_monthly_revenue AS (
	SELECT
		TO_CHAR(invoice_date, 'YYYY-MM') AS month,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS net_monthly_revenue
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY (TO_CHAR(invoice_date, 'YYYY-MM'))
),

prev_revenue AS (
	SELECT
		month,
		net_monthly_revenue,
		LAG(net_monthly_revenue) OVER(ORDER BY month) AS prev_net_monthly_revenue
	FROM net_monthly_revenue
)

SELECT
	month,
	ROUND(net_monthly_revenue, 2) AS net_monthly_revenue,
	ROUND(prev_net_monthly_revenue, 2) AS prev_net_monthly_revenue,
	ROUND(100 * (net_monthly_revenue - prev_net_monthly_revenue) / prev_net_monthly_revenue,2) AS mom_growth_pct
FROM prev_revenue
ORDER BY month;

-- Result:
--   the first month (2009-12) has no previous month, so MoM is empty
--
-- Conclusion:
--   the same pattern repeats in both years:
--     - December to February: decline (2010-12: -45.80%;
--       January: -22.41% and -23.54%; February: -13.07% and -13.77%)
--     - March: growth (+43.16% and +35.98%)
--     - April to July: no stable direction, growth and decline alternate
--       (only April and July decline in both years)
--     - August to November: growth in every month of both years
--   the largest growth, May 2011 (+51.63%), follows the weakest month (April 2011),
--   so it is a recovery from a low base rather than a strong month

-- Year-over-year (YoY) comparison: the same month of two years side by side
-- Year 1: 2009-12 to 2010-11, year 2: 2010-12 to 2011-11 (not calendar years)
-- Rows are sorted from December to November (month_num % 12 puts December first)
-- ROLLUP((month_num, month)): the two columns are grouped as one, so only one Total row is added
-- Growth % for each metric = (year 2 - year 1) / year 1 * 100, calculated from unrounded values

WITH revenue_by_year AS (
	SELECT
		EXTRACT(MONTH FROM invoice_date) AS month_num,
		COALESCE(TO_CHAR(invoice_date, 'FMMonth'), 'Total') AS month,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_revenue_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_revenue_y2,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS orders_amount_y1,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS orders_amount_y2,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS monthly_orders_y1,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS monthly_orders_y2
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY ROLLUP((EXTRACT(MONTH FROM invoice_date), TO_CHAR(invoice_date, 'FMMonth')))
)

SELECT
	month_num,
	month,
	ROUND(net_revenue_y1,2) AS net_revenue_y1,
	ROUND(net_revenue_y2,2) AS net_revenue_y2,
	ROUND(100*(net_revenue_y2 - net_revenue_y1) / net_revenue_y1,2) AS revenue_yoy_pct,
	ROUND(orders_amount_y1,2) AS orders_amount_y1,
	ROUND(orders_amount_y2,2) AS orders_amount_y2,
	monthly_orders_y1,
	monthly_orders_y2,
	ROUND(100.0 * (monthly_orders_y2 - monthly_orders_y1) / monthly_orders_y1,2) AS orders_yoy_pct,
	ROUND(orders_amount_y1 / monthly_orders_y1,2) AS aov_y1,
	ROUND(orders_amount_y2 / monthly_orders_y2,2) AS aov_y2,
	ROUND(100.0 * ((orders_amount_y2 / monthly_orders_y2) - (orders_amount_y1 / monthly_orders_y1)) / 
								(orders_amount_y1 / monthly_orders_y1),2) AS aov_yoy_pct
FROM revenue_by_year
ORDER BY month_num % 12;

-- Result:
--   orders: 19,694 + 18,901 = 38,595 (matches the control number, control check passed)
--   revenue: 9,188,552.63 + 9,350,120.74 = 18,538,673.37
--   (matches the control number; the difference of 0.01 is due to rounding)
--   year 2 vs year 1: revenue +1.76%, orders -4.03%, AOV +5.97%
--
-- Conclusion:
--   revenue in year 2 grew because orders became larger, not because there were more orders
--   the effect is strongest from June to October: AOV in year 2 is 11.87% - 16.86% higher
--   than in the same months of year 1, while the number of orders is lower in most of these months
--   (only September has slightly more orders: +1.74%)
--
--   possible reasons for the higher AOV (hypotheses, to be checked in section 4.6):
--     - more different products in one order
--     - higher prices
--     - larger quantity of each product in an order

--- 2.2.1 Revenue Growth Extremes

-- Top 3 months by MoM growth and top 3 by MoM decline
-- MoM growth is calculated as in 2.2; the previous month revenue is shown
-- to see whether a large change comes from a low or high base
-- IS NOT NULL in the subqueries: with ORDER BY ... DESC, PostgreSQL puts NULL first,
-- so the first month (no previous month) would take a place in the top 3

WITH net_monthly_revenue AS (
	SELECT
		TO_CHAR(invoice_date, 'YYYY-MM') AS month,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS net_monthly_revenue
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY (TO_CHAR(invoice_date, 'YYYY-MM'))
),

prev_revenue AS (
	SELECT
		month,
		net_monthly_revenue,
		LAG(net_monthly_revenue) OVER(ORDER BY month) AS prev_net_monthly_revenue
	FROM net_monthly_revenue
),

mom_growth AS (
	SELECT
		month,
		ROUND(net_monthly_revenue, 2) AS net_monthly_revenue,
		ROUND(prev_net_monthly_revenue, 2) AS prev_net_monthly_revenue,
		ROUND(100 * (net_monthly_revenue - prev_net_monthly_revenue) / prev_net_monthly_revenue,2) AS mom_growth_pct
	FROM prev_revenue
)

SELECT
	month,
	net_monthly_revenue,
	prev_net_monthly_revenue,
	mom_growth_pct
FROM mom_growth
WHERE mom_growth_pct IN (SELECT 
							mom_growth_pct
						FROM mom_growth
						WHERE mom_growth_pct IS NOT NULL
						ORDER BY mom_growth_pct DESC
						LIMIT 3)
   OR mom_growth_pct IN (SELECT 
							mom_growth_pct
						FROM mom_growth
						WHERE mom_growth_pct IS NOT NULL
						ORDER BY mom_growth_pct
						LIMIT 3)
ORDER BY mom_growth_pct DESC;

-- Result:
--   growth:  2011-05 +51.63%, 2011-09 +44.24%, 2010-03 +43.16%
--   decline: 2010-12 -45.80%, 2011-04 -29.05%, 2011-01 -23.54%
--
-- Conclusion:
--   2011-05 (+51.63%): recovery from the weakest month of the period
--     (previous month 482,901.21), not a strong month
--   2011-09 (+44.24%): real growth from a normal level (702,583.98),
--     the start of the autumn peak season
--   2010-03 (+43.16%): seasonal recovery after February, which is weak in both years
--   2010-12 (-45.80%): seasonal drop after the November peak (1,400,559.24)
--   2011-01 (-23.54%): seasonal drop, January 2010 shows almost the same change (-22.41%, see 2.2)
--   2011-04 (-29.05%): mostly explained by fewer trading days
--     (21 vs 27 in March 2011; amount of orders per day changed only by -3.83%, see 2.3)
--
--   4 of 6 are seasonal, 1 is a recovery from a low base, 1 is explained by fewer trading days


--- 2.3 Orders & Customers Trend

-- Which metric drives the monthly change of the orders amount
-- orders_amount = orders x AOV, so (1 + amount %) = (1 + orders %) x (1 + AOV %)
-- orders per customer = orders with a customer / active customers
-- (orders without a customer are excluded, they do not belong to any customer)
-- values of revenue, orders, AOV and customers are shown in 2.1;
-- here only MoM % and the new metric (orders per customer) are shown
-- the first month (2009-12) has no previous month, so MoM is empty
-- trading_days: days with at least one order in the month
-- orders_amount_per_day = orders_amount / trading days (removes the effect of different month lengths)

WITH metrics AS (
	SELECT
		TO_CHAR(invoice_date, 'YYYY-MM') AS month,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders_amount,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders,
		COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS customers,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS orders_with_customer,
		COUNT(DISTINCT DATE(invoice_date)) FILTER (WHERE NOT is_cancellation AND NOT is_service 
				AND NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order) AS trading_days
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY TO_CHAR(invoice_date, 'YYYY-MM')
),

prev_metrics AS (
	SELECT
		month,
		orders_amount,
		trading_days,
		LAG(orders_amount) OVER(ORDER BY month) AS prev_orders_amount,
		orders,
		LAG(orders) OVER(ORDER BY month) AS prev_orders,
		orders_amount / orders AS aov,
		LAG(orders_amount / orders) OVER(ORDER BY month) AS prev_aov,
		customers,
		LAG(customers) OVER(ORDER BY month) AS prev_customers,
		1.0 * orders_with_customer / customers AS orders_per_customer,
		LAG(1.0 * orders_with_customer / customers) OVER(ORDER BY month) AS prev_orders_per_customer,
		orders_amount / trading_days AS orders_amount_per_day,
		LAG(orders_amount / trading_days) OVER(ORDER BY month) AS prev_orders_amount_per_day
	FROM metrics
)

SELECT
	month,
	trading_days,
	ROUND(orders_amount_per_day,2) AS orders_amount_per_day,
	ROUND(orders_per_customer,2) AS orders_per_customer,
	ROUND(100 * (orders_amount - prev_orders_amount) / prev_orders_amount,2) AS orders_amount_mom_pct,
	ROUND(100.0 * (orders - prev_orders) / prev_orders,2) AS orders_mom_pct,
	ROUND(100 * (aov - prev_aov) / prev_aov,2) AS aov_mom_pct,
	ROUND(100.0 * (customers - prev_customers) / prev_customers,2) AS customers_mom_pct,
	ROUND(100.0 * (orders_per_customer - prev_orders_per_customer) / prev_orders_per_customer,2) AS orders_per_customer_mom_pct,
	ROUND(100 * (orders_amount_per_day - prev_orders_amount_per_day) / prev_orders_amount_per_day,2) AS orders_amount_per_day_mom_pct
FROM prev_metrics
ORDER BY month;

-- Result:
--   control check: 2010-02: (1 + 13.09%) x (1 - 22.29%) = 1 - 12.12%, matches orders_amount_mom_pct
--   orders per customer: from 1.31 (2011-02) to 1.60 (2010-11)
--
-- Conclusion:
--   customers place few orders per month (1.31 - 1.60), and this value changes little,
--   so the orders amount (about customers x orders per customer x AOV)
--   is driven mainly by the number of active customers and AOV
--
--   growth months (March, September, October 2010; March, May, September 2011):
--   growth comes from more orders and more customers (orders +25.56% to +38.77%,
--   customers +23.56% to +36.54%), while AOV changes little (+0.28% to +6.36%)
--
--   November is different: in both years customers ordered more often
--   (orders per customer +13.21% in 2010 and +14.11% in 2011, the highest values: 1.60 and 1.59),
--   while the number of customers grew less (+7.65% and +22.00%)
--
--   August in both years: fewer orders (-7.04% and -7.73%) but larger orders (AOV +14.83% and +13.45%)
--
--   December 2010: all main metrics fell by 43% - 46%, orders per customer almost did not change (-1.64%)
--   there were only 20 trading days (26 in November); per day the amount of orders fell by 29.77%,
--   so fewer trading days explain only part of the drop, the rest is the end of the peak season
--
--   April 2011: the amount of orders fell by 25.20%, but per day only by 3.83%;
--   the drop is mostly explained by fewer trading days (21 vs 27 in March 2011)
--
-- Limitation: orders per customer is calculated within one month;
--   how often customers return from month to month (retention) is not analysed here

--- Summary of section 2

-- Analysis period: 2009-12 to 2011-11 (24 full months)
--   net revenue: 18,538,673.38 | orders: 38,595 | AOV: 490.37 | unique active customers: 5,823
--
-- Main conclusion:
--   revenue grew only slightly (+1.76%), and only because orders became larger
--     (AOV +5.97%), while the number of orders fell (-4.03%)
--
-- Year 2 vs year 1:
--   the effect of larger orders is strongest from June to October (AOV +11.87% to +16.86%)
--
-- Seasonality (the same pattern in both years):
--   - peak season from September to November, November is the strongest month
--   - decline from December to February
--   - flat level from March to August
--
-- What drives monthly changes:
--   customers place 1.31 - 1.60 orders per month, so the orders amount depends mainly
--   on the number of active customers and AOV
--   in November customers also order more often (the highest orders per customer: 1.60 and 1.59)
--
-- Calendar effect (compared with the previous month):
--   trading days = days with at least one order (COUNT(DISTINCT DATE(invoice_date)))
--   December 2010: 20 trading days against 26 in November 2010;
--     the orders amount -45.97% for the month, but -29.77% per trading day:
--     fewer days explain a part of the drop, the rest is the usual fall after the November peak
--   April 2011: 21 trading days against 27 in March 2011 (Easter and an extra public holiday
--     on 29 April 2011);
--     the orders amount -25.20% for the month, but only -3.83% per trading day:
--     almost all of the drop comes from the calendar
--
-- Questions answered in other parts:
--   - why AOV is higher in year 2: section 4.6 - more products per order (+8.16%),
--     a slightly lower amount per product (-2.03%); section 5 - the growth comes almost
--     only from orders without customer ID
--   - how often customers come back (retention): see the BigQuery part

----------------------------------------------------------------------------------------------------------------

-- 3. Country Performance

-- Analysis period: 2009-12-01 to 2011-11-30, the same as in section 2
-- (December 2011 is partial and would distort monthly averages)
-- Control numbers: revenue 18,538,673.38, orders 38,595 (see Analysis period in section 2)

-- Data quality checks for the country column

-- Check 1: list of countries with orders, orders amount and revenue
-- GROUPING(country) puts the Total row last

SELECT
	COALESCE(country, 'Total') AS country,
	COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders,
	SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders_amount,
	SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue
FROM online_retail_clean
WHERE invoice_date < '2011-12-01'
GROUP BY ROLLUP(country)
ORDER BY GROUPING(country), revenue DESC;

-- Result:
--   43 values in country; Total matches the control numbers (control check passed)
--   not real countries:
--     "Unspecified": 24 orders, revenue 10,914.01
--     "European Community": 3 orders
--   non-standard names (interpretation, not from the data):
--     EIRE is most likely Ireland (the Irish name of the country),
--     RSA is most likely South Africa (Republic of South Africa);
--     the list has no separate "Ireland" or "South Africa", so there are no duplicates
--   Channel Islands and West Indies are regions, not countries
--   Nigeria has negative revenue (-34.48): more returns than sales in the period

-- Unspecified orders in detail (visual check)

SELECT *
FROM online_retail_clean
WHERE country = 'Unspecified' AND invoice_date < '2011-12-01';

-- Result: normal product orders, some with a customer (e.g. 16320, 12743), some without
-- Decision: Unspecified and European Community are kept as separate groups
--   (there is no information to assign them to a country)

-- Check 2: customers with orders from more than one country
-- STRING_AGG shows the list of countries of each customer
-- customers are counted by orders (customer orders filter), the same as in sections 2 and 3

WITH count_countries_per_customer AS (
	SELECT
		customer_id,
		STRING_AGG(DISTINCT country, ', ') FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order) AS country,
		COUNT(DISTINCT country) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order) AS count_country
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND has_customer
	GROUP BY customer_id
)

SELECT
	customer_id,
	count_country,
	country
FROM count_countries_per_customer
WHERE count_country > 1;

-- Result:
--   12 customers have orders from 2 countries (e.g. 12422: Australia, Switzerland)
--   most of them have close IDs (12370 - 12457)
--   none of them has "Unspecified", so the country of Unspecified orders cannot be found by customer
--   all 12 customers bought in two countries outside the UK, so in 3.1 (UK vs other countries)
--   each of them is counted once and the groups add up to 5,823
-- Decision: in country analysis a customer is counted in each country where they bought;
--   so the sum of customers by country will be 5,823 + 12 = 5,835


--- 3.1 UK vs Other countries

-- Revenue, orders, AOV and customers: United Kingdom vs all other countries
-- "Other countries" also includes Unspecified (24 orders) and European Community (3 orders):
--   their country is not known, but they are too small to change the result (see Check 1)
-- Shares are calculated from the Total row: MAX(...) FILTER (WHERE segment = 'Total') OVER ()
--   (SUM() OVER () would also add the Total row and double the denominator)
-- AOV = orders_amount / orders, the same as in section 2

WITH rows_with_segment AS (
	SELECT
		*,
		CASE WHEN country = 'United Kingdom' THEN 'United Kingdom' ELSE 'Other countries' END AS segment
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
),

metrics AS (
	SELECT
		COALESCE(segment, 'Total') AS segment,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders_amount,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders,
		COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS customers
	FROM rows_with_segment
	GROUP BY ROLLUP(segment)
)

SELECT
	segment,
	ROUND(revenue,2) AS revenue,
	ROUND(100.0 * revenue / MAX(revenue) FILTER (WHERE segment = 'Total') OVER (), 2) AS revenue_pct,
	orders,
	ROUND(100.0 * orders / MAX(orders) FILTER (WHERE segment = 'Total') OVER (), 2) AS orders_pct,
	ROUND(orders_amount / orders, 2) AS aov,
	customers,
	ROUND(100.0 * customers / MAX(customers) FILTER (WHERE segment = 'Total') OVER (), 2) AS customers_pct
FROM metrics
ORDER BY segment = 'Total', revenue DESC;

-- Result:
--   Total matches the control numbers: revenue 18,538,673.38, orders 38,595, customers 5,823
--   (control check passed)
--   customers of the two groups add up to 5,823: the 12 customers with two countries
--   bought only outside the UK, so they are counted once (see Check 2)
--
--   United Kingdom:   85.34% of revenue, 91.61% of orders, 91.24% of customers, AOV 456.38
--   Other countries:  14.66% of revenue,  8.39% of orders,  8.76% of customers, AOV 861.17
--
-- Conclusion:
--   the UK is the main market: 91.24% of customers and 85.34% of revenue
--   but the AOV of other countries is about 1.9 times higher (861.17 vs 456.38),
--   so 8.76% of customers with 8.39% of orders bring 14.66% of revenue
--   this means that customers from other countries place larger orders;
--   a possible reason is delivery costs and conditions (a hypothesis, not checked in the data)

--- 3.2 Country Performance

-- Revenue, orders, AOV and customers by country, with shares of the Total
-- the same metrics and share calculation as in 3.1
-- a customer is counted in each country where they bought (see Check 2)

WITH metrics AS (
	SELECT
		COALESCE(country, 'Total') AS country,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders_amount,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders,
		COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS customers
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY ROLLUP(country)
)

SELECT
	country,
	ROUND(revenue,2) AS revenue,
	ROUND(100.0 * revenue / MAX(revenue) FILTER (WHERE country = 'Total') OVER (), 2) AS revenue_pct,
	orders,
	ROUND(100.0 * orders / MAX(orders) FILTER (WHERE country = 'Total') OVER (), 2) AS orders_pct,
	ROUND(orders_amount / orders, 2) AS aov,
	customers,
	ROUND(100.0 * customers / MAX(customers) FILTER (WHERE country = 'Total') OVER (), 2) AS customers_pct
FROM metrics
ORDER BY country = 'Total', revenue DESC;

-- Result:
--   43 countries; Total matches the control numbers (control check passed)
--   sum of customers by country: 5,835 = 5,823 + 12 customers with two countries (see Check 2)
--
-- Conclusion:
--   United Kingdom: 85.34% of revenue, 91.61% of orders, 91.24% of customers
--   only 4 of the other 42 countries have more than 1% of revenue:
--     EIRE 3.22%, Netherlands 2.88%, Germany 1.99%, France 1.55%
--
--   two types of markets among them:
--     - EIRE and Netherlands: few customers (3 and 22) with very large orders
--       (AOV 1,071.33 and 2,526.04; the Netherlands has the highest AOV of all countries);
--       revenue depends on a few customers, which is a concentration risk
--     - Germany and France: many customers (106 and 92), AOV close to the UK (511.99 and 525.16)
--
--   Hong Kong and Bermuda have no customer IDs (customers = 0)
--
-- Limitation: for countries with very few orders (1-3), AOV is not reliable

--- 3.3 International Revenue Concentration

-- How many countries make most of the international revenue (all countries except the UK)
-- Shares are calculated from the international revenue, not from the total revenue
-- Cumulative share: running sum of revenue from the largest country to the smallest
-- ROWS UNBOUNDED PRECEDING: countries with equal revenue are added one by one

WITH revenue_by_country AS (
	SELECT
		country,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND country <>'United Kingdom'
	GROUP BY country
),

total_cum_revenue AS (
	SELECT
		country,
		revenue,
		SUM(revenue) OVER() AS total_revenue,
		SUM(revenue) OVER (ORDER BY revenue DESC ROWS UNBOUNDED PRECEDING) AS cum_revenue
	FROM revenue_by_country
)

SELECT
	country,
	ROUND(revenue,2) AS revenue,
	ROUND(total_revenue, 2) AS total_revenue,
	ROUND(100 * revenue / total_revenue,4) AS revenue_pct,
	ROUND(100 * cum_revenue / total_revenue,4) AS cum_revenue_pct
FROM total_cum_revenue
ORDER BY revenue DESC;

-- Result:
--   42 countries; international revenue: 2,718,127.20 (matches "Other countries" in 3.1)
--   the last cumulative share is 100.0000; before Nigeria it is slightly above 100% (100.0013),
--   because Nigeria has negative revenue (-34.48)
--
-- Conclusion:
--   international revenue is highly concentrated:
--     - 2 countries (EIRE, Netherlands): 41.60%
--     - 4 countries (+ Germany, France): 65.71%
--     - 8 countries (+ Australia, Switzerland, Spain, Sweden): 81.47%
--   the other 34 countries together bring less than 19%
--   EIRE and the Netherlands have only 25 customers together (see 3.2),
--   so more than 40% of the international revenue depends on a few customers (checked in 3.4)

--- 3.4 Customer Dependency by Country

-- Which markets depend on one large customer
-- Countries: top 9 by revenue = the UK (the largest market, see 3.1) + the top 8 international markets (see 3.3)
-- For each country: its largest customer by revenue and the share of the country revenue
-- The share is calculated from the whole country revenue, including orders without a customer:
--   this is the part of the market that would be lost together with this customer
-- The last column shows the share of the largest customer in the international revenue
--   (not calculated for the UK)
-- International = all countries except United Kingdom
--   (including 'Unspecified' and 'European Community')

WITH revenue_by_country AS (
	SELECT
		country,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS orders,
		COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
						AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer) AS customers
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY country
	ORDER BY revenue DESC
	LIMIT 9
),

revenue_by_customer AS (
	SELECT
		country,
		customer_id,
		SUM(line_amount) AS revenue_by_cust
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
  			AND has_customer
 			AND NOT is_service
  			AND country IN (SELECT country FROM revenue_by_country)
	GROUP BY country, customer_id
),

high_customer_by_country AS (
	SELECT
		country,
		customer_id,
		revenue_by_cust,
		ROW_NUMBER() OVER (PARTITION BY country ORDER BY revenue_by_cust DESC, customer_id) AS num_rev
	FROM revenue_by_customer
),

revenue_by_int_country AS (
	SELECT
		country,
		SUM(line_amount) FILTER(WHERE NOT is_service) AS revenue
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND country <>'United Kingdom'
	GROUP BY country
),

total_int_rev AS (
	SELECT
		country,
		revenue,
		SUM(revenue) OVER() AS total_int_revenue
	FROM revenue_by_int_country
)

SELECT
	c.country,
	c.orders,
	c.customers,
	ROUND(c.revenue,2) AS total_revenue,
	h.customer_id,
	ROUND(h.revenue_by_cust,2) AS high_cust_revenue,
	ROUND(100.0 * h.revenue_by_cust / c.revenue,2) AS high_cust_revenue_pct,
	ROUND(t.total_int_revenue,2) AS total_int_revenue,
	ROUND(100.0 * h.revenue_by_cust / t.total_int_revenue, 2) AS high_cust_revenue_pct_in_net_revenue
FROM revenue_by_country c
LEFT JOIN high_customer_by_country h
	ON c.country = h.country AND h.num_rev = 1
LEFT JOIN total_int_rev t
	ON c.country = t.country
ORDER BY total_revenue DESC;

-- Result:
--   international revenue: 2,718,127.20 (matches 3.1 and 3.3, control check passed)

-- Conclusion (groups are a conditional split, not a standard):
--   high dependency (largest customer > 50% of the country revenue):
--     Netherlands 95.72% (1 of 22 customers), Australia 86.03% (1 of 15), Sweden 54.35% (1 of 19)
--   medium (20% - 50%):
--     EIRE 49.97% (1 of only 3 customers), Switzerland 24.84%, Spain 22.64%
--   low (below 20%):
--     France 11.20%, Germany 8.51%; the UK for comparison: 3.58% (1 of 5,313 customers)
--   the two countries with the highest AOV (Netherlands 2,526.04, Australia 1,948.44, see 3.2)
--   are the markets with one dominant customer
--
--   three customers make 35.04% of the international revenue:
--     14646 (Netherlands) 18.82%, 14156 (EIRE) 10.96%, 12415 (Australia) 5.26%
--   losing 14646 would mean losing almost the whole Dutch market (95.72%)
--     and 18.82% of the international revenue;
--   Germany and France have the lowest dependency (many customers, no dominant one)

--- 3.5 Market Growth (Year 2 vs Year 1)

-- Which markets grow and which decline, and which metric drives the change
-- Year 1: 2009-12 to 2010-11, year 2: 2010-12 to 2011-11 (the same as in 2.2)
-- AOV = orders_amount / orders, calculated for each year from unrounded values
-- NULLIF(..., 0): COUNT returns 0 (not NULL) when there are no rows,
--   so it protects from division by zero
-- market_status: both years / new (no revenue in year 1) / lost (no revenue in year 2)

WITH revenue_by_year AS (
	SELECT
		COALESCE(country, 'Total') AS country,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_revenue_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_revenue_y2,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS orders_amount_y1,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS orders_amount_y2,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS orders_y1,
		COUNT(DISTINCT invoice) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS orders_y2,
		COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer AND invoice_date < '2010-12-01') AS customers_y1,
		COUNT(DISTINCT customer_id) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND has_customer AND invoice_date >= '2010-12-01') AS customers_y2
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY ROLLUP (country)
)

SELECT
	country,
	ROUND(net_revenue_y1,2) AS net_revenue_y1,
	ROUND(net_revenue_y2,2) AS net_revenue_y2,
	ROUND(100.0 * (net_revenue_y2 - net_revenue_y1) / NULLIF(net_revenue_y1, 0),2) AS revenue_yoy_pct,
	ROUND(100.0 * (orders_y2 - orders_y1) / NULLIF(orders_y1, 0), 2) AS orders_yoy_pct,
	ROUND(100.0 * (orders_amount_y2 / NULLIF(orders_y2,0) - orders_amount_y1 / NULLIF(orders_y1,0)) /
					NULLIF(orders_amount_y1 / NULLIF(orders_y1,0),0),2) AS aov_yoy_pct,
	ROUND(100.0 * (customers_y2 - customers_y1) / NULLIF(customers_y1, 0), 2) AS customers_yoy_pct,
	CASE WHEN net_revenue_y1 IS NULL THEN '2 new'
		WHEN net_revenue_y2 IS NULL THEN '3 lost'
		ELSE '1 both years'
	END AS market_status
FROM revenue_by_year
ORDER BY  country = 'Total', market_status, net_revenue_y1 DESC NULLS LAST;

-- Result:
--   Total matches 2.2: revenue +1.76%, orders -4.03%, AOV +5.97% (control check passed);
--   customers +1.32%
--   lost markets show -100% for orders and customers but an empty revenue change:
--   in year 2 COUNT returns 0, while SUM returns NULL
--   customers change is empty where there are no customers with ID in year 1
--   (Bermuda, Hong Kong - no customer IDs at all, see 3.2; Lebanon - 0 customers in year 1)
--
-- Conclusion:
--   the UK is almost stable: revenue -0.23%, orders -6.23%, AOV +6.65%, customers -0.79%,
--   so the total growth of revenue in year 2 comes from other countries
--
--   growing markets with many customers (Germany, France, Spain, Switzerland, Belgium):
--     growth comes from more customers and more orders, while AOV is lower
--     (e.g. France: customers +100.00%, orders +68.84%, AOV -16.77%)
--
--   markets with one dominant customer (see 3.4) change through order size:
--     Australia: revenue +366.59%, AOV +189.07%, while customers -35.71%
--     Netherlands: revenue +3.48%, AOV +39.89%, while customers -59.09%
--
--   declining markets: EIRE -26.53% (the number of customers did not change, AOV -17.84%),
--     Sweden -28.51%, Denmark -60.52%
--
--   small markets (e.g. Japan +721.28%, Lebanon +700.13%) have a very low base in year 1,
--     so their growth % is not reliable
--   3 new markets and 5 lost markets, all with a very small revenue (below 3,100)


--- Summary of section 3

-- Analysis period: 2009-12 to 2011-11 (the same as in section 2)
--
-- Two markets:
--   United Kingdom:   85.34% of revenue, 91.61% of orders, 91.24% of customers
--   Other countries:  14.66% of revenue,  8.39% of orders,  8.76% of customers
--   AOV of other countries is about 1.9 times higher than in the UK (861.17 vs 456.38)
--
-- International revenue is concentrated:
--   8 of 42 countries make 81.47% of the international revenue
--   (EIRE, Netherlands, Germany, France, Australia, Switzerland, Spain, Sweden)
--
-- Customer dependency:
--   in the Netherlands, Australia and Sweden one customer makes more than half of the country revenue
--   (95.72%, 86.03%, 54.35%); EIRE has only 3 customers
--   three customers make 35.04% of the international revenue
--   Germany and France have the lowest dependency (many customers, no dominant one)
--
-- Growth (year 2 vs year 1):
--   the UK is almost stable (revenue -0.23%), so the total growth (+1.76%) comes from other countries
--   markets with many customers (Germany, France, Spain, Switzerland, Belgium)
--     grow through more customers and orders, while AOV is lower
--   markets with one dominant customer (Australia, Netherlands) change through order size
--   declining markets: EIRE -26.53%, Sweden -28.51%, Denmark -60.52%
--
-- Data quality notes:
--   Unspecified and European Community: country is not known (27 orders in total)
--   12 customers bought in two countries; they are counted in each country
--   small markets (a few orders) have unreliable AOV and growth %
--   Hong Kong and Bermuda have no customer IDs

-------------------------------------------------------------------------------------------------------------------------------
								
-- 4. Product Performance

-- Analysis period: 2009-12-01 to 2011-11-30, the same as in sections 2 and 3
-- Control numbers: revenue 18,538,673.38, orders 38,595 (see Analysis period in section 2)
-- A product = stock_code
-- Revenue = NOT is_service (sales minus returns), the same as in sections 2 and 3
-- Checks 1 and 2 use the orders filter (only products that were sold)

-- Data quality checks for products

-- Check 1: number of products (stock codes) in orders

SELECT
	COUNT(DISTINCT stock_code) AS count_stock_code
FROM online_retail_clean
WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01';

-- Result: 4,723 stock codes

-- Check 2: stock codes with more than one description
-- STRING_AGG shows all descriptions of each code

SELECT
	stock_code,
	STRING_AGG(DISTINCT description, '; ') AS description,
	COUNT(DISTINCT description) AS count_description
FROM online_retail_clean
WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
		AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01'
GROUP BY stock_code
HAVING COUNT(DISTINCT description) > 1;

-- Distribution of stock codes by the number of descriptions

WITH description_by_stock_code AS (
	SELECT
		stock_code,
		COUNT(DISTINCT description) AS count_description
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
		AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01'
	GROUP BY stock_code
),

calculate_stock_code AS (
	SELECT
		count_description,
		COUNT(*) AS num_of_stock_code
	FROM description_by_stock_code
	GROUP BY count_description
)

SELECT
	count_description,
	num_of_stock_code,
	ROUND(100.0 * num_of_stock_code / SUM(num_of_stock_code) OVER(),2) AS num_of_stock_code_pct
FROM calculate_stock_code;
	
-- Result:
--   4,124 codes (87.32%) have one description
--   599 codes have more than one description:
--     2 descriptions: 550 (11.65%), 3: 42 (0.89%), 4: 7 (0.15%)
--
--   most differences are the same product written in a different way:
--     different spelling: POLKADOT / SPOTTY / RETROSPOT, DOILEY / DOILY, DOOR MAT / DOORMAT
--     punctuation and spaces: NUMBER TILE VINTAGE FONT 5 / NUMBER TILE VINTAGE FONT, 5
--     typos: MINIATURE / MINITURE, MISELTOE / MISTLETOE
--     different word order: GREEN REGENCY TEACUP AND SAUCER / TEACUP AND SAUCER REGENCY GREEN
--   a few codes look like different variants or even different products:
--     22433: WATERING CAN GREEN DINOSAUR / WATERING CAN PINK BUNNY (different design)
--     22829: BROCANTE SHELF WITH HOOKS / SWEETHEART WIRE WALL TIDY (different names)
--     22191: EAU DE NIL / IVORY DINER WALL CLOCK (different colour)
--     22952: 60 CAKE CASES / 72 CAKE CASES (different pack size)
--
-- Decision: products are analysed by stock_code (the product ID in sales)
--   for the product name one description per code is used: MAX(description)
--   (a simple rule: the last description in alphabetical order, not the newest one)
-- Limitation: some codes may include several designs, colours or pack sizes

--- 4.1 Top 10 Products by Revenue

-- Top 10 products by revenue, with the share of the total revenue and the cumulative share
-- Revenue = NOT is_service (sales minus returns), the same as in sections 2 and 3
-- Product name: MAX(description) only from order lines (orders filter),
--   because stock adjustment lines have descriptions like "damaged", "smashed", "?" (see Check 2)
-- Cumulative share: ROWS UNBOUNDED PRECEDING, the same as in 3.3

WITH net_revenue AS (
	SELECT
		stock_code,
		MAX(description) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS description,
		SUM(line_amount) AS net_revenue_by_code
	FROM online_retail_clean
	WHERE NOT is_service AND invoice_date < '2011-12-01'
	GROUP BY stock_code
),

total_cum_revenue AS (
	SELECT
		stock_code,
		description,
		net_revenue_by_code,
		SUM(net_revenue_by_code) OVER() AS total_net_revenue_by_code,
		SUM(net_revenue_by_code) OVER(ORDER BY net_revenue_by_code DESC ROWS UNBOUNDED PRECEDING) AS cum_net_revenue_by_code
	FROM net_revenue
)

SELECT
	stock_code,
	description,
	ROUND(net_revenue_by_code,2) AS net_revenue_by_code,
	ROUND(total_net_revenue_by_code,2) AS total_net_revenue_by_code,
	ROUND(100.0 * net_revenue_by_code / total_net_revenue_by_code, 2) AS net_revenue_by_code_pct,
	ROUND(cum_net_revenue_by_code, 2) AS cum_net_revenue_by_code,
	ROUND(100.0 * cum_net_revenue_by_code / total_net_revenue_by_code, 2) AS cum_net_revenue_by_code_pct
FROM total_cum_revenue
ORDER BY net_revenue_by_code DESC NULLS LAST
LIMIT 10;

-- Result:
--   total revenue: 18,538,673.38 (matches the control numbers, control check passed)
--   top 3: REGENCY CAKESTAND 3 TIER 1.66%, WHITE HANGING HEART T-LIGHT HOLDER 1.35%,
--     RED RETROSPOT JUMBO BAG 0.96%
--   top 10 products together: 7.63% of revenue

-- How many products make 80% of revenue

WITH net_revenue AS (
	SELECT
		stock_code,
		SUM(line_amount) AS net_revenue_by_code
	FROM online_retail_clean
	WHERE NOT is_service AND invoice_date < '2011-12-01'
	GROUP BY stock_code
),

total_cum_revenue AS (
	SELECT
		stock_code,
		net_revenue_by_code,
		SUM(net_revenue_by_code) OVER() AS total_net_revenue_by_code,
		SUM(net_revenue_by_code) OVER(ORDER BY net_revenue_by_code DESC ROWS UNBOUNDED PRECEDING) AS cum_net_revenue_by_code
	FROM net_revenue
),

total_stock_code AS (
	SELECT
		COUNT(DISTINCT stock_code) AS total_stock_code
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01'
)

SELECT
	COUNT(*) AS count_stock_code_rev_80_pct,
	total_stock_code,
	ROUND(100.0 * COUNT(*) / total_stock_code, 2) AS count_stock_code_pct
FROM
	(SELECT
		stock_code,
		100.0 * cum_net_revenue_by_code / total_net_revenue_by_code AS cum_net_revenue_by_code_pct
	FROM total_cum_revenue)
CROSS JOIN total_stock_code
WHERE cum_net_revenue_by_code_pct <= 80
GROUP BY total_stock_code;

-- Result: 1,037 of 4,723 products (21.96%) make up to 80% of revenue
--   (4,723 = products sold in the period, see Check 1)
--
-- Conclusion:
--   revenue does not depend on a few products: the largest product makes only 1.66%,
--   the top 10 make 7.63%
--   about 22% of products make 80% of revenue (close to the 80/20 rule);
--   the other ~78% of products make only about 20% of revenue (a long tail)
--   this is different from customers: in section 3, three customers make
--   35.04% of the international revenue, while for products there is no such risk
	

--- 4.2 Price Distribution

-- Which prices are low and which are high for this business
-- (needed to call a product "cheap" or "expensive" in 4.3)
-- Price of a product = sales amount / units sold, only order lines (orders filter):
--   returns are not used, so the price is not changed by returns
--   (the same price definition is used in 4.3)
-- It is the average price weighted by units: products sold at different prices
--   get the average price of all their units
-- Step 1 (CTE): one price per product; step 2: distribution of these prices,
--   so each product is counted once, not once per order line
-- PERCENTILE_CONT returns double precision, so ::numeric is needed before ROUND

WITH price_by_product AS (
	SELECT
		stock_code,
		SUM(line_amount) / SUM(quantity) AS avg_price_by_product
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01'
	GROUP BY stock_code
)

SELECT
	COUNT(*) AS count_stock_code,
	ROUND(AVG(avg_price_by_product),2) AS avg_price,
	ROUND(MIN(avg_price_by_product),2) AS min_price,
	ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY avg_price_by_product)::numeric,2) AS q1,
	ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY avg_price_by_product)::numeric,2) AS q2_median,
	ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY avg_price_by_product)::numeric,2) AS q3,
	ROUND(MAX(avg_price_by_product),2) AS max_price
FROM price_by_product;

-- Result:
--   4,723 products (matches Check 1, control check passed)
--   min 0.00, Q1 1.01, median 1.97, Q3 3.95, max 206.44, average 3.57
--
-- Conclusion:
--   half of the products cost less than 1.97; the middle 50% cost from 1.01 to 3.95
--   the average (3.57) is almost twice the median (1.97): a few expensive products
--   pull the average up, so the median describes a typical price better

-- The 5 cheapest and the 5 most expensive products (check of both ends)
-- ROW_NUMBER with stock_code as the second key: the same result on every run

WITH price_by_product AS (
	SELECT
		stock_code,
		MAX(description) AS description,
		SUM(line_amount) / SUM(quantity) AS avg_price_by_product
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01'
	GROUP BY stock_code
),

row_num AS (
	SELECT
		stock_code,
		description,
		avg_price_by_product,
		ROW_NUMBER() OVER(ORDER BY avg_price_by_product, stock_code) AS num_min,
		ROW_NUMBER() OVER(ORDER BY avg_price_by_product DESC, stock_code) AS num_max
	FROM price_by_product
)

SELECT
	stock_code,
	description,
	ROUND(avg_price_by_product,3) AS avg_price
FROM row_num
WHERE num_min <= 5 OR num_max <= 5
ORDER BY avg_price_by_product;

-- Result:
--   the minimum price (0.001) is PADS TO MATCH ALL CUSHIONS (see section 1):
--     a technical price, not a market one; it does not change the quartiles (1 of 4,723 products)
--   without it the cheapest products cost 0.040 - 0.063 (stencils, pens, pencils)
--   the most expensive products are furniture (116.000 - 206.444):
--     wall dresser, mirror, sideboard, kitchen cabinets; real products, not service lines
-- Decision: all 4,723 products stay in the distribution

--- 4.3 Top 10 Products by Quantity

-- Top 10 products by net quantity (units sold minus units returned),
--   with their revenue, average price and rank by revenue
-- Quantity filter: NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
--   stock adjustments (losses, damages) and zero price lines are not sales;
--   returns (is_cancellation) stay, so the quantity is net, like revenue;
--   is_cancelled_order is not excluded: the sale and its cancellation cancel each other out
-- RANK() is calculated for all products before the top 10 filter
-- avg_price = sales amount / units sold, only order lines (the same as in 4.2);
--   NULLIF protects from products without sales in the period (15 codes)
-- price group: avg_price compared with the quartiles of all product prices (see 4.2);
--   the quartiles are not rounded before the comparison
-- AS MATERIALIZED: without it PostgreSQL 16.11 returned all rows for qty_rank <= 10
--   (qty_rank = 1 worked correctly); MATERIALIZED makes the CTE run first,
--   so the WHERE filter is applied as a normal filter
-- the product #1 by revenue is added to the result for comparison (net_rev_rank = 1)

WITH total_qty_net_rev AS (
	SELECT
		stock_code,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation AND NOT is_cancelled_order)
				/ NULLIF(SUM(quantity) FILTER(WHERE NOT is_cancellation AND NOT is_cancelled_order), 0) AS avg_price,
		MAX(description) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS description,
		SUM(quantity) AS qty_by_stock_code,
		SUM(line_amount) AS net_rev_by_code
	FROM online_retail_clean
	WHERE NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price AND invoice_date < '2011-12-01'
	GROUP BY stock_code
),

q_for_price AS (
	SELECT
		PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY avg_price)::numeric AS q1,
		PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY avg_price)::numeric AS q2_median,
		PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY avg_price)::numeric AS q3
	FROM total_qty_net_rev
),

rank_total_cum AS MATERIALIZED (
	SELECT
		stock_code,
		description,
		avg_price,
		qty_by_stock_code,
		SUM(qty_by_stock_code) OVER() AS total_qty,
		SUM(qty_by_stock_code) OVER(ORDER BY qty_by_stock_code DESC ROWS UNBOUNDED PRECEDING) AS cum_qty,
		RANK() OVER(ORDER BY qty_by_stock_code DESC) AS qty_rank,
		net_rev_by_code,
		SUM(net_rev_by_code) OVER() AS total_net_rev,
		RANK() OVER(ORDER BY net_rev_by_code DESC) AS net_rev_rank
	FROM total_qty_net_rev
)

SELECT
	stock_code,
	description,
	ROUND(avg_price,2) AS avg_price,
	CASE WHEN avg_price < q1 THEN '1 below Q1'
			WHEN avg_price < q2_median THEN '2 Q1 - median'
			WHEN avg_price < q3 THEN '3 median - Q3'
			WHEN avg_price >= q3 THEN '4 above Q3'
			ELSE 'no sales'
	END AS q_group,
	qty_by_stock_code,
	total_qty,
	ROUND(100.0 * qty_by_stock_code / total_qty, 2) AS qty_pct,
	cum_qty,
	ROUND(100.0 * cum_qty / total_qty, 2) AS cum_qty_pct,
	qty_rank,
	ROUND(net_rev_by_code, 2) AS net_rev_by_code,
	ROUND(total_net_rev, 2) AS total_net_rev,
	ROUND(100.0 * net_rev_by_code / total_net_rev, 2) AS rev_pct,
	net_rev_rank
FROM rank_total_cum
CROSS JOIN q_for_price
WHERE qty_rank <= 10 OR net_rev_rank = 1
ORDER BY qty_rank;

-- Result:
--   total revenue with this filter: 18,538,673.38, the same as the control number:
--   the excluded lines have no money, they only change the quantity (control check passed)
--   ranks by revenue match 4.1
--   the quantity filter gives 4,738 stock codes (see the next query), 15 more than the products sold (4,723, see Check 1):
--   these codes have no sales in the orders filter: they have only returns
--   (most likely of products bought before 2009-12) or only fully cancelled orders

WITH total_qty_net_rev AS (
	SELECT
		stock_code,
		SUM(quantity) AS qty_by_stock_code
	FROM online_retail_clean
	WHERE NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price AND invoice_date < '2011-12-01'
	GROUP BY stock_code
),

cumulative_qty AS (
	SELECT
		stock_code,
		SUM(qty_by_stock_code) OVER() AS total_qty,
		SUM(qty_by_stock_code) OVER(ORDER BY qty_by_stock_code DESC ROWS UNBOUNDED PRECEDING) AS cum_qty
	FROM total_qty_net_rev
),

cumulative_qty_pct AS (
	SELECT
		stock_code,
		100.0 * cum_qty / total_qty AS cum_qty_pct
	FROM cumulative_qty
),

total_stock_code AS (
	SELECT
		COUNT(DISTINCT stock_code) AS total_stock_code
	FROM online_retail_clean
	WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2011-12-01'
),

codes_qty_filter AS (
	SELECT
		COUNT(*) AS codes_in_qty_filter
	FROM total_qty_net_rev
)

SELECT
	COUNT(*) AS num_stock_code_qty_80_pct,
	total_stock_code,
	codes_in_qty_filter,
	ROUND(100.0 * COUNT(*) / total_stock_code, 2) AS count_stock_code_pct
FROM cumulative_qty_pct
CROSS JOIN total_stock_code
CROSS JOIN codes_qty_filter
WHERE cum_qty_pct <= 80
GROUP BY total_stock_code, codes_in_qty_filter;

-- Result: 1,057 of 4,723 products (22.38%) make up to 80% of units
--   (4,738 stock codes in the quantity filter, see the note above)
--
-- Conclusion:
--   as with revenue, there is no high concentration in a few products:
--   the top product makes 0.98% of units, the top 10 make 7.26%
--   about 22% of products make 80% of units (21.96% for revenue in 4.1)
--
--   4 products are in both top 10 lists (by units and by revenue):
--     RED RETROSPOT JUMBO BAG (units #2, revenue #3), WHITE HANGING HEART T-LIGHT HOLDER (#4, #2),
--     SMALL POPCORN HOLDER (#5, #9), ASSORTED COLOUR BIRD ORNAMENT (#6, #5)
--   the other 6 top products by units are cheap: their prices (0.21 - 0.74)
--     are below Q1 of all product prices (1.01, see 4.2)
--     e.g. WORLD WAR 2 GLIDERS: #1 by units, #152 by revenue, price 0.23
--   7 of the top 10 by units are below Q1, none is above Q3 (3.95)
--   and the opposite: REGENCY CAKESTAND 3 TIER is #1 by revenue,
--     but only #53 by units; its price (12.48) is above Q3
--
-- Limitation: a unit is not the same for all products
--   (e.g. PACK OF 72 CAKE CASES is one unit), so units of different products
--   can be compared only with care

--- 4.4 Product Growth (Year 2 vs Year 1)

-- Query 1:
-- How the assortment changed between the years and how it changed the revenue
-- Year 1: 2009-12 to 2010-11, year 2: 2010-12 to 2011-11 (the same as in 2.2 and 3.5)
-- Sold in a year = has sales lines (orders filter) AND net revenue of the year > 0
--   (sales more than returns); COALESCE: a year without rows gives NULL, not 0
-- Status of a stock code:
--   1 both years / 2 new (sold only in year 2) / 3 discontinued (sold only in year 1)
--   4 sold, but returns >= sales in each year
--   5 no sales: only returns or fully cancelled orders (the 15 codes from 4.3)
--   6 not products: service codes, stock adjustments, zero price lines
-- Exception: PADS is "both years" (14 sales lines in year 1, 3 in year 2):
--   its price is technical (0.001, see 4.2), so the net revenue rule does not work for it
--   (in year 1 its returns are more than its sales: -36.59)
-- Revenue = NOT is_service (sales minus returns), so the Total matches the control numbers

WITH stock_code_by_year AS (
	SELECT
		stock_code,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_rev_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_rev_y2,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS sales_lines_y1,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS sales_lines_y2,
		COUNT(*) FILTER(WHERE NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price) AS qty_filter_lines
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY stock_code
),

sold_status AS (
	SELECT
		stock_code,
		net_rev_y1,
		net_rev_y2,
		sales_lines_y1,
		sales_lines_y2,
		qty_filter_lines,
		sales_lines_y1 > 0 AND COALESCE(net_rev_y1, 0) > 0 AS sold_y1,
		sales_lines_y2 > 0 AND COALESCE(net_rev_y2, 0) > 0 AS sold_y2
	FROM stock_code_by_year
),

stock_code_status AS (
	SELECT
		stock_code,
		net_rev_y1,
		net_rev_y2,
		CASE	WHEN stock_code = 'PADS' THEN '1 both years'
				WHEN sold_y1 AND sold_y2 THEN '1 both years'
				WHEN sold_y2 THEN '2 new'
				WHEN sold_y1 THEN '3 discontinued'
				WHEN sales_lines_y1 > 0 OR sales_lines_y2 > 0 THEN '4 sold, but returns >= sales'
				WHEN qty_filter_lines > 0 THEN '5 no sales: returns or cancelled orders'
				ELSE '6 not products: service, stock adjustments, zero price'
		END AS status_sale
	FROM sold_status
),

group_by_status_sale AS (
	SELECT
		COALESCE(status_sale, 'Total') AS status_sale,
		COUNT(*) AS count_stock_codes,
		SUM(net_rev_y1) AS net_rev_y1,
		SUM(net_rev_y2) AS net_rev_y2
	FROM stock_code_status
	GROUP BY ROLLUP (status_sale)
)

SELECT
	status_sale,
	count_stock_codes,
	ROUND(net_rev_y1,2) AS net_rev_y1,
	ROUND(100.0 * net_rev_y1 / MAX(net_rev_y1) FILTER (WHERE status_sale = 'Total') OVER (), 2) AS net_rev_y1_pct,
	ROUND(net_rev_y2, 2) AS net_rev_y2,
	ROUND(100.0 * net_rev_y2 / MAX(net_rev_y2) FILTER (WHERE status_sale = 'Total') OVER (), 2) AS net_rev_y2_pct,
	CASE WHEN status_sale = '1 both years' OR status_sale = 'Total' THEN
			ROUND(100.0 * (net_rev_y2 - net_rev_y1) / NULLIF(net_rev_y1, 0), 2) 
	END AS net_rev_yoy_pct
FROM group_by_status_sale
ORDER BY status_sale = 'Total', status_sale;

-- Result:
--   Total revenue: 9,188,552.63 (year 1) and 9,350,120.74 (year 2), +1.76%,
--   the same as in 2.2 and 3.5 (control check passed)
--   codes with sales: 3,137 + 652 + 917 + 17 = 4,723 (matches Check 1)
--   group 5 has 15 codes, as in 4.3
--   group 4 (17 codes): e.g. 20715 - customer 14156 (EIRE) bought 400 units on 2010-01-07
--     and returned all of them 13 days later; a month later 455 units were written off
--   the sales lines rule alone was not enough: e.g. 22722 had 1 sale in year 1, returned,
--     and 823 sales in year 2, so it is new, not "both years"
--
-- Conclusion:
--   the assortment changed a lot between the years:
--     917 stock codes sold in year 1 were not sold in year 2 (7.60% of year 1 revenue)
--     652 new stock codes in year 2 made 20.89% of year 2 revenue
--   stock codes sold in both years made 12.88% less revenue in year 2
--   so the total growth (+1.76%) comes from new stock codes, not from the old assortment
--   year 2 had fewer stock codes (3,137 + 652 = 3,789) than year 1 (3,137 + 917 = 4,054)
--
-- Limitation: a new stock code may be an old product with a new code
--   (e.g. new packaging), so the number of really new products may be lower


-- Query 2:
-- Top 10 growth and top 10 decline among stock codes sold in both years
-- Change = revenue year 2 - revenue year 1; sorted by the change in money, not in %
--   (% on a small base is not reliable, see 3.5)
-- Share of a product: its change / total growth (for growth) or / total decline (for decline);
--   not / net change, because growth and decline have different signs
-- first_sale, last_sale: dates of sales lines only (orders filter)
-- Period of sales (3 months = a quarter of a year):
--   launched in year 1: first sale on or after 2010-03-01
--   stopped in year 2: last sale before 2011-09-01
--   full period: the rest
--   a product launched late and stopped early gets "launched in year 1"
-- RANK() is calculated before the filter; AS MATERIALIZED, see 4.3

WITH stock_code_by_year AS (
	SELECT
		stock_code,
		MAX(description) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS description,
		MIN(invoice_date) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS first_sale,
		MAX(invoice_date) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS last_sale,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_rev_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_rev_y2,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS sales_lines_y1,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS sales_lines_y2,
		COUNT(*) FILTER(WHERE NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price) AS qty_filter_lines
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY stock_code
),

sold_status AS (
	SELECT
		stock_code,
		description,
		first_sale,
		last_sale,
		CASE	
			WHEN first_sale >= '2010-03-01' THEN '3 launched in year 1'
			WHEN last_sale < '2011-09-01' THEN '2 stopped in year 2'
			ELSE '1 full period'
		END AS period_status,
		net_rev_y1,
		net_rev_y2,
		qty_filter_lines,
		sales_lines_y1 > 0 AND COALESCE(net_rev_y1, 0) > 0 AS sold_y1,
		sales_lines_y2 > 0 AND COALESCE(net_rev_y2, 0) > 0 AS sold_y2
	FROM stock_code_by_year
),

stock_code_status_both_years AS (
	SELECT
		stock_code,
		description,
		first_sale,
		last_sale,
		period_status,
		net_rev_y1,
		net_rev_y2,
		net_rev_y2 - net_rev_y1 AS yoy_net_rev,
		ROUND(100.0 * (net_rev_y2 - net_rev_y1) / NULLIF(net_rev_y1,0),2) AS yoy_net_rev_pct
	FROM sold_status
	WHERE stock_code = 'PADS' OR (sold_y1 AND sold_y2)
),

row_num_for_inc_dec AS MATERIALIZED (
	SELECT
		stock_code,
		description,
		first_sale,
		last_sale,
		period_status,
		net_rev_y1,
		SUM(net_rev_y1) OVER() AS total_net_rev_y1,
		net_rev_y2,
		SUM(net_rev_y2) OVER() AS total_net_rev_y2,
		yoy_net_rev,
		yoy_net_rev_pct,
		SUM(yoy_net_rev) OVER() AS total_yoy_net_rev,
		SUM(yoy_net_rev) FILTER (WHERE yoy_net_rev > 0) OVER () AS total_growth,
		SUM(yoy_net_rev) FILTER (WHERE yoy_net_rev < 0) OVER () AS total_decline,
		CASE WHEN (net_rev_y2 - net_rev_y1) > 0 THEN 'growth'
				WHEN (net_rev_y2 - net_rev_y1) = 0 THEN 'no change'
					ELSE 'decline'
		END AS growth_status,
		RANK() OVER(ORDER BY yoy_net_rev) AS rank_decline,
		RANK() OVER(ORDER BY yoy_net_rev DESC) AS rank_growth
	FROM stock_code_status_both_years
)

SELECT
	stock_code,
	description,
	first_sale,
	last_sale,
	period_status,
	net_rev_y1,
	ROUND(total_net_rev_y1, 2) AS total_net_rev_y1,
	net_rev_y2,
	ROUND(total_net_rev_y2, 2) AS total_net_rev_y2,
	yoy_net_rev,
	yoy_net_rev_pct,
	ROUND(total_yoy_net_rev, 2) AS total_yoy_net_rev,
	ROUND(total_growth, 2) AS total_growth,
	ROUND(total_decline, 2) AS total_decline,
	CASE WHEN growth_status = 'growth' THEN ROUND(100.0 * yoy_net_rev / total_growth, 2)
		ELSE ROUND(100.0 * yoy_net_rev / total_decline, 2)
	END AS growth_decline_pct,
	growth_status
FROM row_num_for_inc_dec
WHERE rank_decline <= 10 OR rank_growth <= 10
ORDER BY yoy_net_rev DESC;

-- Result:
--   totals match query 1: year 1 8,491,041.50, year 2 7,397,183.70 (control check passed)
--   stock codes sold in both years: total growth +1,365,807.34, total decline -2,459,665.14,
--     net change -1,093,857.80
--
-- Conclusion:
--   the old assortment did not just fall: it gained 1.37 million and lost 2.46 million
--   7 of the top 10 by growth were launched in year 1 (e.g. JAM MAKING SET WITH JARS:
--     first sale 2010-11-28), so their growth is mostly a full year 2 vs a part of year 1
--   8 of the top 10 by decline were sold during the full period: a real decline
--   WHITE HANGING HEART T-LIGHT HOLDER (#2 by revenue in 4.1) has the largest decline:
--     -54,811.45 (-35.99% of its year 1 revenue; 2.23% of the total decline)
--
-- Limitation: seasonal products may get "launched" or "stopped" only because of their season


-- Query 3:
-- How many products make 80% of the growth and 80% of the decline
--   (stock codes sold in both years, see query 1)
-- Cumulative share separately for growth, no change and decline: PARTITION BY growth_status
--   restarts the running sum for each group
-- ORDER BY ABS(change) DESC: the largest changes first, also for the decline (negative values)
-- Integer division: COUNT / COUNT gives an integer, so 100.0 * is needed

WITH stock_code_by_year AS (
	SELECT
		stock_code,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_rev_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_rev_y2,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS sales_lines_y1,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS sales_lines_y2
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY stock_code
),

sold_status AS (
	SELECT
		stock_code,
		net_rev_y1,
		net_rev_y2,
		sales_lines_y1 > 0 AND COALESCE(net_rev_y1, 0) > 0 AS sold_y1,
		sales_lines_y2 > 0 AND COALESCE(net_rev_y2, 0) > 0 AS sold_y2
	FROM stock_code_by_year
),

stock_code_status_both_years AS (
	SELECT
		stock_code,
		net_rev_y2 - net_rev_y1 AS yoy_net_rev,
		CASE WHEN (net_rev_y2 - net_rev_y1) > 0 THEN 'growth'
				WHEN (net_rev_y2 - net_rev_y1) = 0 THEN 'no change'
					ELSE 'decline'
		END AS growth_status
	FROM sold_status
	WHERE stock_code = 'PADS' OR (sold_y1 AND sold_y2)
),

growth_decline AS (
	SELECT
		stock_code,
		yoy_net_rev,
		growth_status,
		CASE WHEN growth_status = 'growth' THEN 100.0 * yoy_net_rev / 
									SUM(yoy_net_rev) FILTER (WHERE yoy_net_rev > 0) OVER ()
			ELSE 100.0 * yoy_net_rev / SUM(yoy_net_rev) FILTER (WHERE yoy_net_rev < 0) OVER ()
		END AS growth_decline_pct
	FROM stock_code_status_both_years
),

cum_pct AS (
	SELECT
		stock_code,
		yoy_net_rev,
		growth_status,
		growth_decline_pct,
		SUM(growth_decline_pct) OVER(PARTITION BY growth_status 
						ORDER BY ABS(yoy_net_rev) DESC ROWS UNBOUNDED PRECEDING) AS cum_growth_decline_pct
	FROM growth_decline
)

SELECT
	COALESCE(growth_status, 'Total') AS growth_status,
	ROUND(SUM(yoy_net_rev),2) AS yoy_net_rev,
	COUNT(stock_code) AS total_stock_codes,
	CASE WHEN growth_status IN ('growth', 'decline') THEN 
		COUNT(stock_code) FILTER(WHERE cum_growth_decline_pct <= 80) 
	END AS stock_codes_80_pct,
	CASE WHEN growth_status IN ('growth', 'decline') THEN 
			ROUND(100.0 * COUNT(stock_code) FILTER(WHERE cum_growth_decline_pct <= 80) / COUNT(stock_code), 2) 
	END AS stock_codes_pct
FROM cum_pct
GROUP BY ROLLUP (growth_status);

-- Result:
--   growth: 1,012 stock codes, +1,365,807.34; decline: 2,119 stock codes, -2,459,665.14;
--   no change: 6 stock codes with exactly the same revenue in both years:
--     small products with a fixed price and 1-6 sales a year
--     (e.g. 90068: one sale for 7.50 in each year), a coincidence
--   1,012 + 2,119 + 6 = 3,137 ("1 both years" in query 1);
--   the sums match query 2 (control check passed)

-- Conclusion:
--   more products declined (2,119) than grew (1,012)
--   80% of the growth comes from 193 of 1,012 growing products (19.07%)
--   80% of the decline comes from 592 of 2,119 declining products (27.94%)
--   the decline is spread over more products than the growth:
--     it is a general decline of the old assortment, not a problem of a few products

-- Limitation:
--   the data has no stock, supply or price-list information, so the reasons of the decline
--     cannot be checked: a product could sell less in year 2 because of supply or production
--     problems (out of stock), not because customers wanted it less
--   a product sold in both years can be taken off sale during year 2:
--     a few months of sales look like a decline, although it is a planned end of the product

-- Query 4:
-- Change of revenue by period of sales (stock codes sold in both years, see query 1)
-- Period of sales: the same as in query 2
-- "full period" products were sold during both full years: like-for-like comparison

WITH stock_code_by_year AS (
	SELECT
		stock_code,
		MIN(invoice_date) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS first_sale,
		MAX(invoice_date) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order) AS last_sale,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_rev_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_rev_y2,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date < '2010-12-01') AS sales_lines_y1,
		COUNT(*) FILTER(WHERE NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment 
			AND NOT is_zero_price AND NOT is_cancelled_order AND invoice_date >= '2010-12-01') AS sales_lines_y2
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
	GROUP BY stock_code
),

sold_status AS (
	SELECT
		stock_code,
		CASE	
			WHEN first_sale >= '2010-03-01' THEN '3 launched in year 1'
			WHEN last_sale < '2011-09-01' THEN '2 stopped in year 2'
			ELSE '1 full period'
		END AS period_status,
		net_rev_y1,
		net_rev_y2,
		net_rev_y2 - net_rev_y1 AS yoy_net_rev
	FROM stock_code_by_year
	WHERE stock_code = 'PADS' OR ((sales_lines_y1 > 0 AND COALESCE(net_rev_y1, 0) > 0) 
									AND sales_lines_y2 > 0 AND COALESCE(net_rev_y2, 0) > 0)
),

group_by_period_status AS (
	SELECT
		COALESCE(period_status, 'Total') AS period_status,
		COUNT(stock_code) AS count_stock_code,
		SUM(net_rev_y1) AS net_rev_y1,
		SUM(net_rev_y2) AS net_rev_y2,
		SUM(yoy_net_rev) AS yoy_net_rev
	FROM sold_status
	GROUP BY ROLLUP (period_status)
)

SELECT
	period_status,
	count_stock_code,
	ROUND(100.0 * count_stock_code / MAX(count_stock_code) FILTER (WHERE period_status = 'Total') OVER (),2) 
											AS count_stock_code_pct,
	ROUND(net_rev_y1, 2) AS net_rev_y1,
	ROUND(100.0 * net_rev_y1 / MAX(net_rev_y1) FILTER (WHERE period_status = 'Total') OVER (),2) 
											AS net_rev_y1_pct,
	ROUND(net_rev_y2, 2) AS net_rev_y2,
	ROUND(100.0 * net_rev_y2 / MAX(net_rev_y2) FILTER (WHERE period_status = 'Total') OVER (),2) 
											AS net_rev_y2_pct,
	ROUND(yoy_net_rev, 2) AS yoy_net_rev,
	ROUND(100.0 * yoy_net_rev / NULLIF(net_rev_y1, 0), 2) AS yoy_net_rev_pct
FROM group_by_period_status
ORDER BY period_status = 'Total', period_status;

-- Result:
--   3,137 stock codes, change -1,093,857.80: the same as in queries 1-3 (control check passed)
--
-- Conclusion:
--   like-for-like (full period, 1,937 stock codes): revenue fell from 6,136,935.02
--     to 4,883,671.17 (-20.42%): the old assortment lost about a fifth of its revenue
--   products launched in year 1 (662) grew by +643,077.08 (+36.86%), because in year 2
--     they were sold for the full year; this made the decline of the old assortment
--     look smaller (-12.88% in query 1)
--   products stopped in year 2 (538) lost -483,671.03 (-79.34%)
--   so the total growth (+1.76%) depends on new and recently launched products,
--     while the products sold all the time are declining

-- Limitation: the same as in query 2 (seasonal products may get "launched" or "stopped"
--   only because of their season)


--- 4.5 Assortment Breadth per Customer

-- Query 1:
-- Do customers buy a wider assortment in year 2 than in year 1?
-- Active customer of a year: at least one order in the year (customer orders filter),
--   the same as in sections 2 and 3
-- Assortment breadth of a customer = number of different stock codes bought in the year
-- Assortment of a year = stock codes with sales lines in the year (orders filter, all customers,
--   also without customer ID): year 1 4,072, year 2 3,797
--   in 4.4 (sales lines AND net revenue > 0) the numbers are 4,054 and 3,789:
--   the difference is 18 and 8 stock codes where all sales of the year were returned
-- Here "bought" = at least one sales line in the year, even if it was returned later
--   (the question is which products customers chose, not which products made money, see 4.4)
-- Share = stock codes of the customer / assortment of the year
-- Row "Y2 vs Y1": % change for counts (customers, stock codes per customer);
--   shares (_pct) are compared by the values in the Y1 and Y2 rows
-- UNION ALL adds the "Y2 vs Y1" row under the Y1 and Y2 rows (the same columns and types)

WITH sku_by_year AS (
	SELECT
		customer_id,
		has_customer,
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		stock_code
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
),

count_sku_by_year_cust AS (
	SELECT
		customer_id,
		year,
		COUNT(DISTINCT stock_code) AS count_sku_by_cust
	FROM sku_by_year
	WHERE has_customer
	GROUP BY customer_id, year	
),

count_total_sku_by_year AS (
	SELECT
		year,
		COUNT(DISTINCT stock_code) AS total_sku_by_year
	FROM sku_by_year
	GROUP BY year	
),

join_tables AS (
	SELECT
		c.customer_id,
		c.year,
		c.count_sku_by_cust,
		y.total_sku_by_year,
		100.0 * c.count_sku_by_cust / y.total_sku_by_year AS sku_by_cust_pct
	FROM count_sku_by_year_cust c
	JOIN count_total_sku_by_year y
	ON c.year = y.year
),

stats AS (
	SELECT
		year,
		MAX(total_sku_by_year) AS assortment,
		COUNT(DISTINCT customer_id) AS customers,
		MIN(count_sku_by_cust) AS min_count_sku,
		ROUND(MIN(sku_by_cust_pct), 4) AS min_pct,
		PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY count_sku_by_cust)::numeric AS q1_count_sku,
		ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY sku_by_cust_pct)::numeric, 3) AS q1_pct,
    	PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY count_sku_by_cust)::numeric AS median_count_sku,
		ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY sku_by_cust_pct)::numeric, 3) AS median_pct,
    	PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY count_sku_by_cust)::numeric AS q3_count_sku,
		ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY sku_by_cust_pct)::numeric, 3) AS q3_pct,
		MAX(count_sku_by_cust) AS max_count_sku,
		ROUND(MAX(sku_by_cust_pct), 2) AS max_pct,
		ROUND(AVG(count_sku_by_cust),2) AS avg_count_sku,
		ROUND(AVG(sku_by_cust_pct), 2) AS avg_pct
	FROM join_tables
	GROUP BY year
)

SELECT *
FROM stats
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	ROUND(100.0 * (MAX(assortment) FILTER (WHERE year = 'Y2') - MAX(assortment) FILTER (WHERE year = 'Y1'))
		/ MAX(assortment) FILTER (WHERE year = 'Y1'), 2) AS assortment,
	ROUND(100.0 * (MAX(customers) FILTER (WHERE year = 'Y2') - MAX(customers) FILTER (WHERE year = 'Y1'))
		/ MAX(customers) FILTER (WHERE year = 'Y1'), 2) AS customers,
	ROUND(100.0 * (MAX(min_count_sku) FILTER (WHERE year = 'Y2') - MAX(min_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(min_count_sku) FILTER (WHERE year = 'Y1'), 2) AS min_count_sku,
	NULL AS min_pct,
	ROUND(100.0 * (MAX(q1_count_sku) FILTER (WHERE year = 'Y2') - MAX(q1_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(q1_count_sku) FILTER (WHERE year = 'Y1'), 2) AS q1_count_sku,
	NULL AS q1_pct,
	ROUND(100.0 * (MAX(median_count_sku) FILTER (WHERE year = 'Y2') - MAX(median_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(median_count_sku) FILTER (WHERE year = 'Y1'), 2) AS median_count_sku,
	NULL AS median_pct,
	ROUND(100.0 * (MAX(q3_count_sku) FILTER (WHERE year = 'Y2') - MAX(q3_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(q3_count_sku) FILTER (WHERE year = 'Y1'), 2) AS q3_count_sku,
	NULL AS q3_pct,
	ROUND(100.0 * (MAX(max_count_sku) FILTER (WHERE year = 'Y2') - MAX(max_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(max_count_sku) FILTER (WHERE year = 'Y1'), 2) AS max_count_sku,
	NULL AS max_pct,
	ROUND(100.0 * (MAX(avg_count_sku) FILTER (WHERE year = 'Y2') - MAX(avg_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(avg_count_sku) FILTER (WHERE year = 'Y1'), 2) AS avg_count_sku,
	NULL AS avg_pct
FROM stats;

-- Result:
--   assortment: 4,072 (year 1) and 3,797 (year 2), -6.75%
--     (4,054 and 3,789 in 4.4: the difference of 18 and 8 stock codes is explained above)
--   customers: 4,236 (year 1) and 4,292 (year 2), +1.32%, the same as in 3.5 (control check passed)
--
--   stock codes per customer:   Y1      Y2      change
--     Q1                        17      15      -11.76%
--     median                    38      34      -10.53%
--     Q3                        78      76       -2.56%
--     max                    1,712   1,732       +1.17%
--     average                62.91   60.03       -4.58%
--
-- Conclusion:
--   the distribution is skewed to the right: the average (60-63) is much higher than the median (34-38),
--     a few customers buy a very wide assortment (max 1,712-1,732 stock codes, 42-46% of the assortment)
--   

--   the decline is in the lower and middle part (Q1 -11.76%, median -10.53%),
--     while customers with a wide assortment did not change much (Q3 -2.56%, max +1.17%)
--   so the representation of products in customers did not grow; for a typical customer it fell
--   (preliminary: new customers in year 2 with 1-2 orders may pull the median down, checked in query 2)

-- Query 2:
-- The same statistics only for customers active during the full period (like-for-like),
--   to remove the effect of customers who came late in year 1 or left early in year 2
-- Full period customer: first order before 2010-03-01 and last order on or after 2011-09-01
--   (the same 3 months rule as for products in 4.4); such a customer always buys in both years
-- full_period_customers: one row per customer (dates over the whole period);
--   then IN keeps only these customers in the customer x year table

WITH sku_by_year AS (
	SELECT
		customer_id,
		has_customer,
		invoice_date,
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		stock_code
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
),

full_period_customers AS (
	SELECT customer_id
	FROM sku_by_year
	WHERE has_customer
	GROUP BY customer_id
	HAVING MIN(invoice_date) < '2010-03-01' AND MAX(invoice_date) >= '2011-09-01'
),

count_sku_by_year_cust AS (
	SELECT
		customer_id,
		year,
		COUNT(DISTINCT stock_code) AS count_sku_by_cust
	FROM sku_by_year
	WHERE has_customer
	  AND customer_id IN (SELECT customer_id FROM full_period_customers)
	GROUP BY customer_id, year
),

count_total_sku_customers_by_year AS (
	SELECT
		year,
		COUNT(DISTINCT stock_code) AS total_sku_by_year,
		COUNT(DISTINCT customer_id) FILTER(WHERE has_customer) AS total_customers
	FROM sku_by_year
	GROUP BY year	
),

join_tables AS (
	SELECT
		c.customer_id,
		c.year,
		c.count_sku_by_cust,
		y.total_sku_by_year,
		y.total_customers,
		100.0 * c.count_sku_by_cust / y.total_sku_by_year AS sku_by_cust_pct
	FROM count_sku_by_year_cust c
	JOIN count_total_sku_customers_by_year y
	ON c.year = y.year
),

stats AS (
	SELECT
		year,
		MAX(total_sku_by_year) AS assortment,
		COUNT(DISTINCT customer_id) AS customers,
		MAX(total_customers) AS total_customers,
		ROUND(100.0 * COUNT(DISTINCT customer_id) / MAX(total_customers), 2) AS pct_by_total_cust,
		MIN(count_sku_by_cust) AS min_count_sku,
		ROUND(MIN(sku_by_cust_pct), 4) AS min_pct,
		PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY count_sku_by_cust)::numeric AS q1_count_sku,
		ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY sku_by_cust_pct)::numeric, 3) AS q1_pct,
    	PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY count_sku_by_cust)::numeric AS median_count_sku,
		ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY sku_by_cust_pct)::numeric, 3) AS median_pct,
    	PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY count_sku_by_cust)::numeric AS q3_count_sku,
		ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY sku_by_cust_pct)::numeric, 3) AS q3_pct,
		MAX(count_sku_by_cust) AS max_count_sku,
		ROUND(MAX(sku_by_cust_pct), 2) AS max_pct,
		ROUND(AVG(count_sku_by_cust),2) AS avg_count_sku,
		ROUND(AVG(sku_by_cust_pct), 2) AS avg_pct
	FROM join_tables
	GROUP BY year
)

SELECT *
FROM stats
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	ROUND(100.0 * (MAX(assortment) FILTER (WHERE year = 'Y2') - MAX(assortment) FILTER (WHERE year = 'Y1'))
		/ MAX(assortment) FILTER (WHERE year = 'Y1'), 2) AS assortment,
	ROUND(100.0 * (MAX(customers) FILTER (WHERE year = 'Y2') - MAX(customers) FILTER (WHERE year = 'Y1'))
		/ MAX(customers) FILTER (WHERE year = 'Y1'), 2) AS customers,
	ROUND(100.0 * (MAX(total_customers) FILTER (WHERE year = 'Y2') - MAX(total_customers) FILTER (WHERE year = 'Y1'))
		/ MAX(total_customers) FILTER (WHERE year = 'Y1'), 2) AS total_customers,
	NULL AS pct_by_total_cust,
	ROUND(100.0 * (MAX(min_count_sku) FILTER (WHERE year = 'Y2') - MAX(min_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(min_count_sku) FILTER (WHERE year = 'Y1'), 2) AS min_count_sku,
	NULL AS min_pct,
	ROUND(100.0 * (MAX(q1_count_sku) FILTER (WHERE year = 'Y2') - MAX(q1_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(q1_count_sku) FILTER (WHERE year = 'Y1'), 2) AS q1_count_sku,
	NULL AS q1_pct,
	ROUND(100.0 * (MAX(median_count_sku) FILTER (WHERE year = 'Y2') - MAX(median_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(median_count_sku) FILTER (WHERE year = 'Y1'), 2) AS median_count_sku,
	NULL AS median_pct,
	ROUND(100.0 * (MAX(q3_count_sku) FILTER (WHERE year = 'Y2') - MAX(q3_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(q3_count_sku) FILTER (WHERE year = 'Y1'), 2) AS q3_count_sku,
	NULL AS q3_pct,
	ROUND(100.0 * (MAX(max_count_sku) FILTER (WHERE year = 'Y2') - MAX(max_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(max_count_sku) FILTER (WHERE year = 'Y1'), 2) AS max_count_sku,
	NULL AS max_pct,
	ROUND(100.0 * (MAX(avg_count_sku) FILTER (WHERE year = 'Y2') - MAX(avg_count_sku) FILTER (WHERE year = 'Y1'))
		/ MAX(avg_count_sku) FILTER (WHERE year = 'Y1'), 2) AS avg_count_sku,
	NULL AS avg_pct
FROM stats;

-- Result:
--   866 customers in both years (change 0.00%): the same customers are compared (control check passed)
--
--   full period customers are 20.44% of active customers in year 1 (866 of 4,236)
--     and 20.18% in year 2 (866 of 4,292)
--
--   stock codes per customer:   Y1        Y2      change
--     Q1                        46        33      -28.26%
--     median                    87        73      -16.09%
--     Q3                    153.75       128      -16.75%
--     average               120.92    105.00      -13.17%
--
-- Conclusion:
--   only about one in five active customers bought during the full period;
--     the other customers came later or left earlier
--   full period customers buy a much wider assortment than all active customers
--     (median 87 vs 38 stock codes in year 1, see query 1)
--   the same customers bought a narrower assortment in year 2: median -16.09%, average -13.17%,
--     much more than the assortment itself (-6.75%); the median share fell from 2.137% to 1.923%
--   the decline is stronger than for all customers (median -10.53%, query 1):
--     new customers did not pull the median down, they partly hid the decline
--   the largest decline is in the lower quarter (Q1 -28.26%)
--   together with 4.4 (full period products: -20.42% revenue): the stable part of the business
--     is shrinking - both the old products and the regular customers' assortment
--
-- Limitation: seasonal customers (e.g. buying only before Christmas) may not pass
--   the full period rule

-- Query 3:
-- Share of revenue from full period customers (the same customers as in query 2)
-- Who is a full period customer: by orders (query 2); how much they bought: net revenue
--   (NOT is_service, sales minus returns), from online_retail_clean, not from sku_by_year
--   (sku_by_year has only order lines), so the total matches the control numbers
-- Both CTEs with revenue have invoice_date < '2011-12-01' (December 2011 is partial)

WITH sku_by_year AS (
	SELECT
		customer_id,
		has_customer,
		invoice_date,
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		stock_code
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
),

full_period_customers AS (
	SELECT customer_id
	FROM sku_by_year
	WHERE has_customer
	GROUP BY customer_id
	HAVING MIN(invoice_date) < '2010-03-01' AND MAX(invoice_date) >= '2011-09-01'
),

total_net_revenue AS (
	SELECT
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01') AS net_rev_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01') AS net_rev_y2
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
),

full_period_customers_net_rev AS (
	SELECT
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date < '2010-12-01' AND
			customer_id IN (
							SELECT customer_id 
							FROM full_period_customers)
		) AS net_rev_full_cust_y1,
		SUM(line_amount) FILTER(WHERE NOT is_service AND invoice_date >= '2010-12-01' AND
			customer_id IN (
							SELECT customer_id 
							FROM full_period_customers)
		) AS net_rev_full_cust_y2
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01'
)

SELECT
	ROUND(net_rev_y1, 2) AS net_rev_y1,
	ROUND(net_rev_full_cust_y1, 2) AS net_rev_full_cust_y1,
	ROUND(100.0 * net_rev_full_cust_y1 / net_rev_y1, 2) AS net_rev_full_cust_y1_pct,
	ROUND(net_rev_y2, 2) AS net_rev_y2,
	ROUND(net_rev_full_cust_y2, 2) AS net_rev_full_cust_y2,
	ROUND(100.0 * net_rev_full_cust_y2 / net_rev_y2, 2) AS net_rev_full_cust_y2_pct,
	ROUND(100.0 * (net_rev_y2 - net_rev_y1) / net_rev_y1, 2) AS net_rev_yoy_pct,
	ROUND(100.0 * (net_rev_full_cust_y2 - net_rev_full_cust_y1) / net_rev_full_cust_y1, 2) AS net_rev_full_cust_yoy_pct
FROM total_net_revenue
CROSS JOIN full_period_customers_net_rev;

-- Result:
--   total revenue: 9,188,552.63 (year 1) and 9,350,120.74 (year 2), +1.76% (control check passed)
--   full period customers: 4,572,532.34 (49.76% of year 1 revenue)
--     and 4,023,464.88 (43.03% of year 2 revenue), -12.01%
--
-- Conclusion:
--   about 20% of active customers (query 2) make about half of the revenue
--     (not 80% as the 80/20 rule would suggest)
--   their revenue fell by 12.01%, while the total revenue grew by 1.76%:
--     the growth comes from other customers (new, not regular, or without customer ID)
--   regular customers buy less (-12.01%) and a narrower assortment (median -16.09%, query 2)


--- 4.6 What Drives AOV

-- Why AOV grew by 5.97% in year 2 while orders fell by 4.03% (see 2.2)
-- AOV = positions per order x units per position x price per unit
--   (positions/orders x units/positions x amount/units = amount/orders)
-- Position = a stock code in an order: lines with the same stock code in one order
--   are added together (CTE orders_by_year: GROUP BY invoice, stock_code)
-- Orders filter for everything, the same as AOV in section 2 (orders_amount / orders)
-- ::numeric: COUNT and SUM(quantity) are integers, so division needs numeric
-- Values are rounded only in the output; % changes are calculated from unrounded values

WITH orders_by_year AS (
	SELECT
		invoice,
		stock_code,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		SUM(quantity) AS quantity,
		SUM(line_amount) AS line_amount
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice, stock_code
),

metrics AS (
	SELECT
		year,
		COUNT(DISTINCT invoice) AS orders,
		COUNT(*) AS positions,
		COUNT(*)::numeric / COUNT(DISTINCT invoice) AS positions_per_order,
		SUM(quantity) AS units,
		SUM(quantity)::numeric / COUNT(*) AS units_per_position,
		SUM(line_amount) / SUM(quantity) AS price_per_unit,
		SUM(line_amount) AS amount,
		SUM(line_amount) / COUNT(*) AS amount_per_position,
		SUM(line_amount) /COUNT(DISTINCT invoice) AS aov
	FROM orders_by_year
	GROUP BY year
)

SELECT 
	year,
	orders,
	positions,
	ROUND(positions_per_order,2) AS positions_per_order,
	units,
	ROUND(units_per_position, 2) AS units_per_position,
	ROUND(price_per_unit, 2) AS price_per_unit,
	ROUND(amount, 2) AS amount,
	ROUND(amount_per_position, 2) AS amount_per_position,
	ROUND(aov, 2) AS aov
FROM metrics
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	ROUND(100.0 * (MAX(orders) FILTER (WHERE year = 'Y2') - MAX(orders) FILTER (WHERE year = 'Y1'))
		/ MAX(orders) FILTER (WHERE year = 'Y1'), 2) AS orders,
	ROUND(100.0 * (MAX(positions) FILTER (WHERE year = 'Y2') - MAX(positions) FILTER (WHERE year = 'Y1'))
		/ MAX(positions) FILTER (WHERE year = 'Y1'), 2) AS positions,
	ROUND(100.0 * (MAX(positions_per_order) FILTER (WHERE year = 'Y2') - MAX(positions_per_order) FILTER (WHERE year = 'Y1'))
		/ MAX(positions_per_order) FILTER (WHERE year = 'Y1'), 2) AS positions_per_order,
	ROUND(100.0 * (MAX(units) FILTER (WHERE year = 'Y2') - MAX(units) FILTER (WHERE year = 'Y1'))
		/ MAX(units) FILTER (WHERE year = 'Y1'), 2) AS units,
	ROUND(100.0 * (MAX(units_per_position) FILTER (WHERE year = 'Y2') - MAX(units_per_position) FILTER (WHERE year = 'Y1'))
		/ MAX(units_per_position) FILTER (WHERE year = 'Y1'), 2) AS units_per_position,
	ROUND(100.0 * (MAX(price_per_unit) FILTER (WHERE year = 'Y2') - MAX(price_per_unit) FILTER (WHERE year = 'Y1'))
		/ MAX(price_per_unit) FILTER (WHERE year = 'Y1'), 2) AS price_per_unit,
	ROUND(100.0 * (MAX(amount) FILTER (WHERE year = 'Y2') - MAX(amount) FILTER (WHERE year = 'Y1'))
		/ MAX(amount) FILTER (WHERE year = 'Y1'), 2) AS amount,
	ROUND(100.0 * (MAX(amount_per_position) FILTER (WHERE year = 'Y2') - MAX(amount_per_position) FILTER (WHERE year = 'Y1'))
		/ MAX(amount_per_position) FILTER (WHERE year = 'Y1'), 2) AS amount_per_position,
	ROUND(100.0 * (MAX(aov) FILTER (WHERE year = 'Y2') - MAX(aov) FILTER (WHERE year = 'Y1'))
		/ MAX(aov) FILTER (WHERE year = 'Y1'), 2) AS aov
FROM metrics;

-- Result:
--   orders: 19,694 + 18,901 = 38,595, -4.03%; amount: 18,925,637.21 (difference 0.01 from rounding)
--   AOV: 476.43 -> 504.88, +5.97% (the same as in 2.2, control check passed)
--   1.0816 x 0.8868 x 1.1047 = 1.0596: the product of the three factors gives the AOV change
--
--   positions per order:   24.09 -> 26.05   +8.16%
--   units per position:    11.84 -> 10.50  -11.32%
--   price per unit:         1.67 -> 1.85   +10.47%
--   amount per position:   19.78 -> 19.38   -2.03%
--     (= units per position x price per unit: 0.8868 x 1.1047 = 0.9797)
--
-- Conclusion:
--   AOV grew only because orders became wider: +8.16% positions per order
--   units per position fell and price per unit grew almost equally,
--     so the amount per position did not grow (-2.03%)
--   with 4.5: customers bought a narrower assortment in a year, but more positions in one order,
--     so they ordered less often, but more at once (interpretation, not checked)
--   price per unit +10.47% may be not only higher prices, but also a different product mix:
--     new stock codes made 20.89% of year 2 revenue (4.4) (hypothesis, not checked)
--
-- Limitation: a unit is not the same for all products (4.3), so units per position
--   and price per unit should be read together


--- Summary of section 4

-- Analysis period: 2009-12 to 2011-11 (the same as in sections 2 and 3)
-- 4,723 products sold (Check 1)
--
-- Product concentration:
--   revenue does not depend on a few products (unlike customers in section 3,
--     where three customers make 35.04% of the international revenue):
--   the largest product makes only 1.66% of revenue, the top 10 make 7.63%
--   about 22% of products make 80% of revenue (close to the 80/20 rule)
--   the same for units: the top product makes 0.98%, the top 10 make 7.26%,
--     about 22% of products make 80% of units
--
-- Prices:
--   the median product price is 1.97 (the middle 50% cost from 1.01 to 3.95)
--   7 of the top 10 products by units are cheaper than Q1 (1.01);
--   the top product by revenue (REGENCY CAKESTAND 3 TIER, 12.48) is more expensive than Q3 (3.95)
--
-- Assortment change (year 2 vs year 1):
--   917 stock codes were not sold in year 2 (7.60% of year 1 revenue)
--   652 new stock codes made 20.89% of year 2 revenue
--   stock codes sold in both years: -12.88%; like-for-like (full period): -20.42%
--   so the total growth (+1.76%) comes from new stock codes, not from the old assortment
--   the decline is spread wider than the growth: 80% of the decline comes from 592 of 2,119
--     declining products (27.94%), 80% of the growth from 193 of 1,012 growing products (19.07%)
--   it is a general decline of the old assortment, not a problem of a few products
--
-- Assortment breadth per customer (representation):
--   a typical customer bought a narrower assortment in year 2:
--     median 38 -> 34 stock codes per customer (-10.53%), more than the assortment fell (-6.75%)
--   full period customers (866, about 20% of active customers) make about half of the revenue
--     (49.76% in year 1, 43.03% in year 2); their revenue fell by 12.01%
--     and their median assortment fell from 87 to 73 stock codes (-16.09%)
--
-- What drives AOV (+5.97%):
--   orders became wider: +8.16% positions per order (24.09 -> 26.05)
--   the amount per position did not grow (-2.03%): fewer units per position (-11.32%)
--     but a higher price per unit (+10.47%)
--   fewer orders (-4.03%) with more customers (+1.32%): fewer orders per customer,
--     but more products in one order
--
-- Main conclusion:
--   the total revenue grows only because of renewal: new stock codes and
--     customers who are not regular (new, occasional or without customer ID)
--   the stable core of the business is shrinking: products sold during the full period
--     lost 20.42% of revenue, and regular customers buy less (-12.01%) and a narrower assortment
--   for the business: growth depends on constantly adding new products and customers,
--     while the regular customers need attention (why do they buy fewer products?)
--
-- Limitations:
--   a new stock code may be an old product with a new code, so "new products" may be fewer
--   seasonal products and customers may get "launched", "stopped" or "not full period"
--     only because of their season
--   a unit is not the same for all products (e.g. PACK OF 72 is one unit)

-------------------------------------------------------------------------------------------------------------------------------

--- 5. Orders: structure and large orders

-- Analysis period: 2009-12-01 to 2011-11-30 (the same as in sections 2-4)
-- Order = invoice with the orders filter (the same as AOV in section 2 and 4.6)
-- Order value = SUM(line_amount) of the order
-- Control numbers: orders 38,595, orders amount 18,925,637.22 (see section 2)

--- 5.1 Order Value Distribution

-- How a typical order and the largest orders changed between the years
-- P90 / P99: 90% / 99% of orders are smaller than this value (P99 = the border of the top 1%)
-- GROUP BY invoice only, year by MIN(invoice_date): some invoices have lines with different
--   times, and GROUP BY invoice, invoice_date split them (38,677 rows instead of 38,595)
-- Row "Y2 vs Y1": % change; min and max are single orders, so their change is not shown

WITH order_value_year AS (
	SELECT 
		invoice,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		SUM(line_amount) AS order_value
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

stats AS (
	SELECT
		year,
		COUNT(*) AS orders,
		SUM(order_value) AS total_order_value,
		MIN(order_value) AS min_order_value,
		PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY order_value)::numeric AS q1_order_value,
		PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY order_value)::numeric AS median_order_value,
		PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY order_value)::numeric AS q3_order_value,
		PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY order_value)::numeric AS p90_order_value,
		PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY order_value)::numeric AS p99_order_value,
		MAX(order_value) AS max_order_value,
		AVG(order_value) AS aov
	FROM order_value_year
	GROUP BY year
)

SELECT 
	year,
	orders,
	ROUND(total_order_value, 2) AS total_order_value,
	min_order_value,
	ROUND(q1_order_value, 2) AS q1_order_value,
	ROUND(median_order_value, 2) AS median_order_value,
	ROUND(q3_order_value, 2) AS q3_order_value,
	ROUND(p90_order_value, 2) AS p90_order_value,
	ROUND(p99_order_value, 2) AS p99_order_value,
	max_order_value,
	ROUND(aov, 2) AS aov
FROM stats
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	ROUND(100.0 * (MAX(orders) FILTER (WHERE year = 'Y2') - MAX(orders) FILTER (WHERE year = 'Y1'))
		/ MAX(orders) FILTER (WHERE year = 'Y1'), 2) AS orders,
	ROUND(100.0 * (MAX(total_order_value) FILTER (WHERE year = 'Y2') - MAX(total_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(total_order_value) FILTER (WHERE year = 'Y1'), 2) AS total_order_value,
	NULL AS min_order_value,
	ROUND(100.0 * (MAX(q1_order_value) FILTER (WHERE year = 'Y2') - MAX(q1_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(q1_order_value) FILTER (WHERE year = 'Y1'), 2) AS q1_order_value,
	ROUND(100.0 * (MAX(median_order_value) FILTER (WHERE year = 'Y2') - MAX(median_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(median_order_value) FILTER (WHERE year = 'Y1'), 2) AS median_order_value,
	ROUND(100.0 * (MAX(q3_order_value) FILTER (WHERE year = 'Y2') - MAX(q3_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(q3_order_value) FILTER (WHERE year = 'Y1'), 2) AS q3_order_value,
	ROUND(100.0 * (MAX(p90_order_value) FILTER (WHERE year = 'Y2') - MAX(p90_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(p90_order_value) FILTER (WHERE year = 'Y1'), 2) AS p90_order_value,
	ROUND(100.0 * (MAX(p99_order_value) FILTER (WHERE year = 'Y2') - MAX(p99_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(p99_order_value) FILTER (WHERE year = 'Y1'), 2) AS p99_order_value,
	NULL AS max_order_value,
	ROUND(100.0 * (MAX(aov) FILTER (WHERE year = 'Y2') - MAX(aov) FILTER (WHERE year = 'Y1'))
		/ MAX(aov) FILTER (WHERE year = 'Y1'), 2) AS aov
FROM stats;

-- Result:
--   orders: 19,694 + 18,901 = 38,595 (-4.03%); amount: 18,925,637.21 (difference 0.01 from rounding);
--   average order value 476.43 -> 504.88 (+5.97%), the same as in 2.2 and 4.6 (control check passed)
--
--                  Y1        Y2       change
--     Q1        150.30    152.64      +1.56%
--     median    300.79    302.72      +0.64%
--     Q3        488.68    484.25      -0.91%
--     P90       898.07    918.83      +2.31%
--     P99     3,759.38  4,311.48     +14.69%
--     average   476.43    504.88      +5.97%
--     max    49,844.99 52,940.94
--
-- Conclusion:
--   the distribution is skewed to the right: the average (476-505) is much higher
--     than the median (301-303)
--   the typical order almost did not change: median +0.64%, Q3 -0.91%
--   the largest orders grew: P99 +14.69%
--   so the AOV growth (+5.97%) comes from the largest orders, not from a typical order


--- 5.2 Order Value Concentration

-- How much of the orders amount comes from the largest orders
-- NTILE(100) OVER (PARTITION BY year ORDER BY order_value DESC): splits the orders of each year
--   into 100 equal groups by value; bucket 1 = top 1% of orders, buckets 1-10 = top 10%
--   (the groups differ by one order at most, because the number of orders is not divisible by 100)
-- Orders amount (orders filter), not net revenue: the same as AOV
-- Row "Y2 vs Y1": % change for amounts, difference in percentage points for shares (_pct)

WITH order_value_year AS (
	SELECT 
		invoice,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		SUM(line_amount) AS order_value
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

bucket_distribution AS (
	SELECT
		year,
		order_value,
		NTILE(100) OVER (PARTITION BY year ORDER BY order_value DESC) AS bucket
	FROM order_value_year
),

stats AS (
	SELECT
		year,
		SUM(order_value) AS total_order_value,
		SUM(order_value) FILTER (WHERE bucket = 1) AS top_1_value,
		100.0 * SUM(order_value) FILTER (WHERE bucket = 1) / SUM(order_value) AS top_1_pct,
		SUM(order_value) FILTER (WHERE bucket <= 10) AS top_10_value,
		100.0 * SUM(order_value) FILTER (WHERE bucket <= 10) / SUM(order_value) AS top_10_pct,
		SUM(order_value) FILTER (WHERE bucket > 10) AS other_90_value
	FROM bucket_distribution
	GROUP BY year
)

SELECT
	year,
	ROUND(total_order_value, 2) AS total_order_value,
	ROUND(top_1_value, 2) AS top_1_value,
	ROUND(top_1_pct, 2) AS top_1_pct,
	ROUND(top_10_value, 2) AS top_10_value,
	ROUND(top_10_pct, 2) AS top_10_pct,
	ROUND(other_90_value, 2) AS other_90_value
FROM stats
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	-- amounts: % change
	ROUND(100.0 * (MAX(total_order_value) FILTER (WHERE year = 'Y2') - MAX(total_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(total_order_value) FILTER (WHERE year = 'Y1'), 2) AS total_order_value,
	ROUND(100.0 * (MAX(top_1_value) FILTER (WHERE year = 'Y2') - MAX(top_1_value) FILTER (WHERE year = 'Y1'))
		/ MAX(top_1_value) FILTER (WHERE year = 'Y1'), 2) AS top_1_value,
	-- shares: difference in percentage points
	ROUND(MAX(top_1_pct) FILTER (WHERE year = 'Y2') - MAX(top_1_pct) FILTER (WHERE year = 'Y1'), 2) AS top_1_pct,
	ROUND(100.0 * (MAX(top_10_value) FILTER (WHERE year = 'Y2') - MAX(top_10_value) FILTER (WHERE year = 'Y1'))
		/ MAX(top_10_value) FILTER (WHERE year = 'Y1'), 2) AS top_10_value,
	ROUND(MAX(top_10_pct) FILTER (WHERE year = 'Y2') - MAX(top_10_pct) FILTER (WHERE year = 'Y1'), 2) AS top_10_pct,
	ROUND(100.0 * (MAX(other_90_value) FILTER (WHERE year = 'Y2') - MAX(other_90_value) FILTER (WHERE year = 'Y1'))
		/ MAX(other_90_value) FILTER (WHERE year = 'Y1'), 2) AS other_90_value
FROM stats;

-- Result:
--   totals match 5.1: 9,382,827.42 (year 1) and 9,542,809.79 (year 2), +1.71% (control check passed)
--
--                           Y1             Y2               change
--     top 1% of orders      15.90%         17.38%           +1.48 p.p.  (amount +11.15%)
--     top 10% of orders     44.68%         47.18%           +2.50 p.p.  (amount +7.40%)
--     other 90% of orders   5,190,370.76   5,040,228.09                 (amount -2.89%)
--
-- Conclusion:
--   10% of orders make almost half of the orders amount (44.68% - 47.18%)
--   the larger the orders, the faster they grew: top 1% +11.15%, top 10% +7.40%,
--     while the other 90% of orders fell by 2.89%
--   so the growth of the orders amount (+1.71%) and of AOV (+5.97%) comes only
--     from the largest orders (see also 5.1: median +0.64%, P99 +14.69%)

--- 5.3 Who Makes Large Orders

-- Query 1:
-- Who makes the largest orders: customers, orders without customer ID, UK vs other countries
-- Segments by NTILE(100) (see 5.2), they do not overlap:
--   1 top 1% (bucket 1), 2 top 2-10% (buckets 2-10, the next 9%), 3 other 90%
--   so top 10% = segments 1 + 2 (amounts can be added, customers cannot:
--   one customer can have orders in both segments)
-- customer_id and country: MAX() by invoice, so one row = one order (the same as in 5.1)
-- SUM(SUM(order_value)) OVER (PARTITION BY year): the inner SUM is the segment amount,
--   the outer SUM adds the segments of the year = the total of the year (denominator of the share)
-- Row "Y2 vs Y1": % change for counts and amounts, difference in percentage points for shares (_pct)

WITH order_value_year AS (
	SELECT 
		invoice,
		MAX(customer_id) AS customer_id,
		MAX(country) AS country,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		SUM(line_amount) AS order_value
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

bucket_distribution AS (
	SELECT
		year,
		customer_id,
		country,
		order_value,
		NTILE(100) OVER (PARTITION BY year ORDER BY order_value DESC) AS bucket
	FROM order_value_year
),

segments AS (
	SELECT
		year,
		CASE WHEN bucket = 1 THEN '1 top 1%'
			 WHEN bucket <= 10 THEN '2 top 2-10%'
			 ELSE '3 other 90%' END AS segment,
		customer_id,
		country,
		order_value
	FROM bucket_distribution
),

stats AS (
	SELECT
		year,
		segment,
		COUNT(*) AS orders,
		SUM(order_value) AS amount,
		100.0 * SUM(order_value) / SUM(SUM(order_value)) OVER (PARTITION BY year) AS amount_pct,
		COUNT(DISTINCT customer_id) AS customers,
		SUM(order_value) FILTER (WHERE customer_id IS NULL) AS no_id_amount,
		100.0 * SUM(order_value) FILTER (WHERE customer_id IS NULL) / SUM(order_value) AS no_id_amount_pct,
		100.0 * SUM(order_value) FILTER (WHERE country = 'United Kingdom') / SUM(order_value) AS uk_amount_pct
	FROM segments
	GROUP BY year, segment
)

SELECT
	year,
	segment,
	orders,
	ROUND(amount, 2) AS amount,
	ROUND(amount_pct, 2) AS amount_pct,
	customers,
	ROUND(no_id_amount, 2) AS no_id_amount,
	ROUND(no_id_amount_pct, 2) AS no_id_amount_pct,
	ROUND(uk_amount_pct, 2) AS uk_amount_pct
FROM stats
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	segment,
	-- counts and amounts: % change
	ROUND(100.0 * (MAX(orders) FILTER (WHERE year = 'Y2') - MAX(orders) FILTER (WHERE year = 'Y1'))
		/ MAX(orders) FILTER (WHERE year = 'Y1'), 2) AS orders,
	ROUND(100.0 * (MAX(amount) FILTER (WHERE year = 'Y2') - MAX(amount) FILTER (WHERE year = 'Y1'))
		/ MAX(amount) FILTER (WHERE year = 'Y1'), 2) AS amount,
	-- shares: difference in percentage points
	ROUND(MAX(amount_pct) FILTER (WHERE year = 'Y2') - MAX(amount_pct) FILTER (WHERE year = 'Y1'), 2) AS amount_pct,
	ROUND(100.0 * (MAX(customers) FILTER (WHERE year = 'Y2') - MAX(customers) FILTER (WHERE year = 'Y1'))
		/ MAX(customers) FILTER (WHERE year = 'Y1'), 2) AS customers,
	ROUND(100.0 * (MAX(no_id_amount) FILTER (WHERE year = 'Y2') - MAX(no_id_amount) FILTER (WHERE year = 'Y1'))
		/ MAX(no_id_amount) FILTER (WHERE year = 'Y1'), 2) AS no_id_amount,
	ROUND(MAX(no_id_amount_pct) FILTER (WHERE year = 'Y2') - MAX(no_id_amount_pct) FILTER (WHERE year = 'Y1'), 2) AS no_id_amount_pct,
	ROUND(MAX(uk_amount_pct) FILTER (WHERE year = 'Y2') - MAX(uk_amount_pct) FILTER (WHERE year = 'Y1'), 2) AS uk_amount_pct
FROM stats
GROUP BY segment
ORDER BY year, segment;

-- Result:
--   orders: 197 + 1,773 + 17,724 = 19,694; 190 + 1,701 + 17,010 = 18,901;
--   shares of top 1% and top 10% match 5.2 (control check passed)
--
--                            customers        amount without ID           share without ID    UK share
--     top 1%      Y1 -> Y2   44 -> 34         383,283.74 -> 454,153.87    25.69% -> 27.38%    70.29% -> 72.09%
--                            -22.73%          +18.49%
--     top 2-10%   Y1 -> Y2   571 -> 540       531,588.54 -> 803,477.59    19.69% -> 28.25%    83.84% -> 82.64%
--                            -5.43%           +51.15%
--     other 90%   Y1 -> Y2   4,134 -> 4,181   150,774.77 -> 150,472.11     2.90% ->  2.99%    91.61% -> 89.71%
--
-- Conclusion:
--   the largest orders are made by few customers, and by fewer in year 2:
--     the top 1% of orders: 44 customers in year 1, 34 in year 2 (-22.73%)
--   large orders are more international: UK makes 70-72% of the top 1% amount,
--     but about 90% of the other orders
--   orders without customer ID are a large part of large orders (20-28% of the amount),
--     but only about 3% of the other orders
--   the amount of large orders without customer ID grew strongly (top 2-10%: +51.15%);
--     from the table: large orders with customer ID (amount - amount without ID)
--     did not grow (top 1%: +95,554.69, top 2-10%: -128,188.83), checked in the control query

-- Control query: AOV of orders with and without customer ID
-- (query 1 showed that large orders without customer ID grew)
-- GROUP BY year, ROLLUP (id_group): a Total row for each year (control);
--   year is outside ROLLUP, so there is no total for both years
-- Median is added because the average is pulled up by large orders (see 5.1)

WITH order_value_year AS (
	SELECT 
		invoice,
		MAX(customer_id) AS customer_id,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		SUM(line_amount) AS order_value
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

id_groups AS (
	SELECT
		year,
		CASE WHEN customer_id IS NULL THEN '2 without ID' ELSE '1 with ID' END AS id_group,
		order_value
	FROM order_value_year
),

stats AS (
	SELECT
		year,
		COALESCE(id_group, '3 Total') AS id_group,
		COUNT(*) AS orders,
		SUM(order_value) AS amount,
		SUM(order_value) / COUNT(*) AS aov,
		PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY order_value)::numeric AS median_order_value
	FROM id_groups
	GROUP BY year, ROLLUP (id_group)
)

SELECT
	year,
	id_group,
	orders,
	ROUND(amount, 2) AS amount,
	ROUND(aov, 2) AS aov,
	ROUND(median_order_value, 2) AS median_order_value
FROM stats
UNION ALL
SELECT
	'Y2 vs Y1' AS year,
	id_group,
	ROUND(100.0 * (MAX(orders) FILTER (WHERE year = 'Y2') - MAX(orders) FILTER (WHERE year = 'Y1'))
		/ MAX(orders) FILTER (WHERE year = 'Y1'), 2) AS orders,
	ROUND(100.0 * (MAX(amount) FILTER (WHERE year = 'Y2') - MAX(amount) FILTER (WHERE year = 'Y1'))
		/ MAX(amount) FILTER (WHERE year = 'Y1'), 2) AS amount,
	ROUND(100.0 * (MAX(aov) FILTER (WHERE year = 'Y2') - MAX(aov) FILTER (WHERE year = 'Y1'))
		/ MAX(aov) FILTER (WHERE year = 'Y1'), 2) AS aov,
	ROUND(100.0 * (MAX(median_order_value) FILTER (WHERE year = 'Y2') - MAX(median_order_value) FILTER (WHERE year = 'Y1'))
		/ MAX(median_order_value) FILTER (WHERE year = 'Y1'), 2) AS median_order_value
FROM stats
GROUP BY id_group
ORDER BY year, id_group;

-- Result:
--   Total: 19,694 / 18,901 orders, AOV 476.43 -> 504.88 (+5.97%), the same as in 5.1 (control check passed)
--
--                  orders               amount                          AOV                  median
--     with ID      18,143 -> 17,570     8,317,180.37 -> 8,134,706.22    458.42 -> 462.99     304.36 -> 302.35
--                  -3.16%               -2.19%                          +1.00%               -0.66%
--     without ID   1,551 -> 1,331       1,065,647.05 -> 1,408,103.57    687.07 -> 1,057.93   105.56 -> 360.33
--                  -14.18%              +32.14%                         +53.98%              +241.35%
--
-- Conclusion:
--   the AOV growth (+5.97%) comes almost only from orders without customer ID:
--     for orders of known customers AOV grew by only 1.00%, and their amount fell by 2.19%
--   orders without customer ID became fewer (-14.18%) but much larger:
--     AOV +53.98%, median 105.56 -> 360.33 (more than 3 times)
--   the type of orders without customer ID changed between the years
--     (possible reasons, not checked: a large buyer without registration,
--     a change in how orders are recorded)
--   the growth of the orders amount (+1.71%) also comes only from orders without customer ID
--
-- Limitation for sections 2 and 4.6: the AOV growth there includes orders without customer ID;
--   for known customers the AOV practically did not change

-- Query 2:
-- When did orders without customer ID change? Monthly view
-- Month of an order: MIN(invoice_date), the same rule as the year in 5.1 - 5.3
-- After GROUP BY invoice in the CTE one row = one order, so COUNT(*) counts orders
-- PERCENTILE_CONT ... WITHIN GROUP (...) FILTER (...): FILTER goes after WITHIN GROUP
-- ROLLUP gives the Total row for the whole period

WITH order_value AS (
	SELECT
		MIN(invoice_date) AS invoice_date,
		invoice,
		SUM(line_amount) AS order_amount,
		MAX(customer_id) AS customer_id
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
)

SELECT
	COALESCE(TO_CHAR(invoice_date, 'YYYY-MM'), 'Total') AS month,
	COUNT(*) FILTER(WHERE customer_id IS NOT NULL) AS count_orders_with_cust_ID,
	COUNT(*) FILTER(WHERE customer_id IS NULL) AS count_orders_without_cust_ID,
	ROUND(100.0 * COUNT(*) FILTER(WHERE customer_id IS NULL) / COUNT(*), 2) 
							AS count_orders_without_cust_ID_pct,				
	ROUND(AVG(order_amount) FILTER(WHERE customer_id IS NULL), 2) AS aov_without_cust_ID,
	ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY order_amount) FILTER (WHERE customer_id IS NULL)::numeric, 2)
							AS median_order_value_without_cust_ID,
	ROUND(100.0 * SUM(order_amount) FILTER(WHERE customer_id IS NULL) / SUM(order_amount), 2) AS order_value_pct_without_cust_ID
FROM order_value
GROUP BY ROLLUP(TO_CHAR(invoice_date, 'YYYY-MM'))
ORDER BY month;

-- Result:
--   Total: 35,713 orders with ID + 2,882 without ID = 38,595 (control check passed)
--   orders without ID: 7.47% of orders and 13.07% of the orders amount; AOV 858.35, median 183.79
--   2010-12: the highest share of the amount without ID (27.20%), but a low median (53.50):
--     many small orders and a few very large ones in the same month
--
--   median order value without ID:
--     year 1 grows step by step: 30.75 (2009-12) -> 93.80 (2010-03) -> 165.98 (2010-08) -> 280.89 (2010-11)
--     year 2 is mostly 250 - 520, and 1,175.38 - 1,309.83 in 2011-08 and 2011-09
--   share of orders without ID by number: about 10% at the start, 4-5% at the end
--     (only 72 - 79 orders a month in 2011-08 and 2011-09 instead of about 130)
--   the highest AOV without ID and share of the amount: 2010-11 (AOV 1,837.76, 19.12%),
--     2010-12 (27.20%), 2011-11 (AOV 2,895.41, 21.76%)
--
-- Conclusion:
--   the change of orders without ID is not one jump in one month, there are two processes:
--   1) small orders without ID become fewer: the number falls, the median grows step by step
--      during both years
--   2) very large orders without ID appear before Christmas (November - December 2010, November 2011)
--   so the growth of AOV without ID (see the control query) comes both from fewer small orders
--     and from seasonal very large orders

-- Query 3a:
-- How large orders (top 10% of each year, see 5.2) without customer ID differ
--   from large orders with customer ID
-- positions = COUNT(DISTINCT stock_code) of an order (the same as in 4.6)
-- AOV = positions per order x units per position x price per unit (see 4.6)
-- UK share by orders amount (the same as in query 1)

WITH order_value_year AS (
	SELECT 
		invoice,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		MAX(customer_id) AS customer_id,
		MAX(country) AS country,
		SUM(line_amount) AS order_value,
		SUM(quantity) AS order_units,
		COUNT(DISTINCT stock_code) AS order_positions
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

bucket_distribution AS (
	SELECT
		year,
		invoice,
		customer_id,
		country,
		order_value,
		order_units,
		order_positions,
		customer_id IS NOT NULL AS has_customer,
		NTILE(100) OVER (PARTITION BY year ORDER BY order_value DESC) AS bucket
	FROM order_value_year
)
	
SELECT
	year,
	has_customer,
	COUNT(*) AS orders,
	COUNT(DISTINCT customer_id) AS count_customers,
	COUNT(DISTINCT country) AS count_countries,
	ROUND(SUM(order_value), 2) AS total_order_value,
	ROUND(100.0 * SUM(order_value) FILTER (WHERE country = 'United Kingdom') / SUM(order_value), 2) AS uk_amount_pct,
	ROUND(AVG(order_value), 2) AS aov,
	ROUND(SUM(order_positions) / COUNT(*), 2) AS positions_per_order,
	ROUND(SUM(order_units) / SUM(order_positions), 2) AS units_per_position,
	ROUND(SUM(order_value) / SUM(order_units), 2) AS price_per_unit
FROM bucket_distribution
WHERE bucket <= 10
GROUP BY year, has_customer;

-- Result:
--   orders: 365 + 1,605 = 1,970 (year 1), 480 + 1,411 = 1,891 (year 2);
--   amount without ID: 914,872.28 and 1,257,631.46 - the same as in query 1 (control check passed)
--
--                          without ID            with ID
--     orders               365 -> 480            1,605 -> 1,411
--     customers            -                     584 -> 548
--     countries            5 -> 3                30 -> 31
--     UK share of amount   97.89% -> 98.81%      73.75% -> 70.98%
--     AOV                  2,506.50 -> 2,620.07  2,042.11 -> 2,299.75
--     positions per order  215.10 -> 220.80      39.08 -> 42.74
--     units per position   2.92 -> 3.31          38.10 -> 29.88
--     price per unit       3.99 -> 3.59          1.37 -> 1.80
--
-- Conclusion:
--   large orders without customer ID have a different nature:
--     almost only UK (98-99% of the amount), about 5 times more positions per order (215-221),
--     only about 3 units per position and a higher price per unit (3.59-3.99)
--   large orders with customer ID are wholesale: many customers and countries,
--     fewer positions, 30-38 units per position and a lower price per unit (1.37-1.80)
--   possible explanation (not checked): orders without ID look like many small retail-like
--     purchases in one order (e.g. combined retail sales or small shops buying "a little of everything")
--   in year 2 there were more large orders without ID (365 -> 480) and fewer with ID (1,605 -> 1,411)


-- Query 3b:
-- The 20 largest orders without customer ID: when, from where, what kind of basket
-- RANK() by order value; units per position = units / positions (1.0 * for a decimal result)

WITH order_value_year AS (
	SELECT 
		invoice,
		MIN(invoice_date) AS invoice_date,
		MAX(country) AS country,
		SUM(line_amount) AS order_value,
		SUM(quantity) AS order_units,
		COUNT(DISTINCT stock_code) AS order_positions
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order AND NOT has_customer
	GROUP BY invoice
),

rank_by_order_value AS (
	SELECT
		invoice,
		invoice_date,
		country,
		order_value,
		order_units,
		order_positions,
		RANK() OVER(ORDER BY order_value DESC) AS rank
	FROM order_value_year
)
	
SELECT
	invoice,
	invoice_date,
	TO_CHAR(invoice_date, 'FMDay') AS weekday,
	country,
	order_value,
	order_positions,
	ROUND(1.0 * order_units / order_positions, 2) AS units_per_position
FROM rank_by_order_value
WHERE rank <= 20;

-- Result:
--   all 20 orders are from the United Kingdom
--   the two largest orders of the whole period are without customer ID:
--     574941 (52,940.94) and 533027 (49,844.99) - the max order values in 5.1
--   the same pattern in both years: two very large orders one week apart in November, on Mondays:
--     531516 (2010-11-08, 45,332.97) and 533027 (2010-11-15, 49,844.99);
--     574941 (2011-11-07, 52,940.94) and 576365 (2011-11-14, 50,653.91);
--     about 100-115 positions and 108-141 units per position
--   503061 (2010-03-29, Monday) and 548203 (2011-03-29, Tuesday): the same date in both years,
--     117-138 positions
--   a series of orders in December 2010 with a similar basket: 140-155 positions, 12-16 units per position
--   a different type: 673-1,106 positions with 3-7 units per position (e.g. 573585, 562955)
--
-- Conclusion:
--   large orders without customer ID are of two types:
--     very large wholesale orders (about 100-155 positions, large quantities)
--     and orders with a very wide basket and small quantities (673-1,106 positions)
--   the repeating dates and similar baskets suggest one regular buyer without customer ID
--     who makes the largest orders before Christmas every year (interpretation, not checked)
--   the averages in query 3a mix these two types


-- Check: do the largest orders without customer ID have the same products?
-- Self-join of positions (stock codes of each order) by stock_code;
--   a.invoice < b.invoice: each pair once, an order is not compared with itself
-- common_pct_of_smaller = common stock codes / positions of the smaller order
-- Jaccard = common stock codes / all different stock codes of both orders
--   (100% = the same basket, 0% = no common products)

WITH positions AS (
	SELECT DISTINCT
		invoice,
		stock_code
	FROM online_retail_clean
	WHERE invoice IN ('531516', '533027', '574941', '576365', '503061', '548203')
		AND NOT is_cancellation AND NOT is_service AND NOT is_stock_adjustment
		AND NOT is_zero_price AND NOT is_cancelled_order
),

sizes AS (
	SELECT
		invoice,
		COUNT(*) AS positions
	FROM positions
	GROUP BY invoice
),

pairs AS (
	SELECT
		a.invoice AS invoice_a,
		b.invoice AS invoice_b,
		COUNT(*) AS common_positions
	FROM positions a
	JOIN positions b
		ON a.stock_code = b.stock_code
		AND a.invoice < b.invoice
	GROUP BY a.invoice, b.invoice
)

SELECT
	p.invoice_a,
	p.invoice_b,
	sa.positions AS positions_a,
	sb.positions AS positions_b,
	p.common_positions,
	ROUND(100.0 * p.common_positions / LEAST(sa.positions, sb.positions), 2) AS common_pct_of_smaller,
	ROUND(100.0 * p.common_positions / (sa.positions + sb.positions - p.common_positions), 2) AS jaccard_pct
FROM pairs p

JOIN sizes sa ON sa.invoice = p.invoice_a
JOIN sizes sb ON sb.invoice = p.invoice_b
ORDER BY p.invoice_a, p.invoice_b;

-- Result:
--   November 2010 pair (531516, 533027): 103 common of 111-115 positions (92.79%, Jaccard 83.74%)
--   November 2011 pair (574941, 576365): 81 common of 99-101 positions (81.82%, Jaccard 68.07%)
--   November 2010 vs November 2011: 21.78% - 29.29% (Jaccard 11.58% - 16.02%)
--   March 2010 vs March 2011: 14.53% (Jaccard 7.14%); other pairs: 6.93% - 22.77%
--
-- Conclusion:
--   the two November orders of each year have almost the same basket (82-93% common products),
--     much more than other pairs of large orders: most likely one buyer who repeats the order
--     a week later (interpretation)
--   between the years the baskets are less similar (22-29%), but the assortment changed a lot (4.4),
--     so the basket alone cannot show if it is the same buyer in both years;
--     the same schedule (two Mondays in November) and size suggest it (interpretation, not checked)
--   the March orders are not similar to the November orders

-- Query 4:
-- Who are the customers with the largest orders (top 1% of orders, with customer ID)?
-- Are they the same customers as in 3.4 (14646 Netherlands, 14156 EIRE, 12415 Australia)?
-- COALESCE(SUM(...), 0): a customer without large orders in a year gets 0, not NULL,
--   so the sum of both years can be used for sorting
-- Shares and the number of customers are calculated in a CTE before LIMIT,
--   so the window functions see all customers of the top 1%, not only the top 10
-- customers_y1 / customers_y2: COUNT(*) FILTER (...) OVER () - control column

WITH order_value_year AS (
	SELECT 
		invoice,
		MAX(customer_id) AS customer_id,
		MAX(country) AS country,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		SUM(line_amount) AS order_value
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

bucket_distribution AS (
	SELECT
		year,
		customer_id,
		country,
		order_value,
		NTILE(100) OVER (PARTITION BY year ORDER BY order_value DESC) AS bucket
	FROM order_value_year
),

top1_customers AS (
	SELECT
		customer_id,
		MAX(country) AS country,
		COUNT(*) FILTER (WHERE year = 'Y1') AS top1_orders_y1,
		COUNT(*) FILTER (WHERE year = 'Y2') AS top1_orders_y2,
		COALESCE(SUM(order_value) FILTER (WHERE year = 'Y1'), 0) AS top1_amount_y1,
		COALESCE(SUM(order_value) FILTER (WHERE year = 'Y2'), 0) AS top1_amount_y2
	FROM bucket_distribution
	WHERE bucket = 1 AND customer_id IS NOT NULL
	GROUP BY customer_id
),

shares AS (
	SELECT
		*,
		100.0 * top1_amount_y1 / SUM(top1_amount_y1) OVER () AS share_y1,
		100.0 * top1_amount_y2 / SUM(top1_amount_y2) OVER () AS share_y2,
		COUNT(*) FILTER (WHERE top1_orders_y1 > 0) OVER () AS customers_y1,
		COUNT(*) FILTER (WHERE top1_orders_y2 > 0) OVER () AS customers_y2
	FROM top1_customers
)

SELECT
	customer_id,
	country,
	top1_orders_y1,
	top1_orders_y2,
	ROUND(top1_amount_y1, 2) AS top1_amount_y1,
	ROUND(top1_amount_y2, 2) AS top1_amount_y2,
	ROUND(share_y1, 2) AS share_y1,
	ROUND(share_y2, 2) AS share_y2,
	customers_y1,
	customers_y2
FROM shares
ORDER BY top1_amount_y1 + top1_amount_y2 DESC, customer_id
LIMIT 10;

-- Result:
--   44 customers in year 1 and 34 in year 2, the same as in query 1 (control check passed)
--
--   customer  country      large orders   amount Y1 -> Y2            share Y1 -> Y2
--   18102     UK           26 -> 26       233,491.13 -> 209,061.37   21.06% -> 17.36%
--   14646     Netherlands  23 -> 23       192,428.16 -> 219,946.39   17.35% -> 18.26%
--   14156     EIRE         10 -> 6        123,817.32 -> 59,111.62    11.17% -> 4.91%
--   17450     UK            3 -> 13        43,464.40 -> 136,316.54    3.92% -> 11.32%
--   12415     Australia     1 -> 8         16,554.88 -> 114,911.88    1.49% -> 9.54%
--   15749     UK            0 -> 3              0.00 -> 44,534.30     0.00% -> 3.70%
--
-- Conclusion:
--   the largest orders of known customers come from the same few wholesale customers as in 3.4:
--     14646 (Netherlands), 14156 (EIRE), 12415 (Australia) and 18102 (the largest UK customer)
--   two customers (18102 and 14646) make 35-38% of the top 1% amount with customer ID,
--     with 23-26 large orders a year each
--   the changes of these customers explain the market changes in 3.5:
--     14156 (EIRE): 10 -> 6 large orders, the amount about halved (EIRE revenue -26.53%)
--     12415 (Australia): 1 -> 8 large orders (Australia revenue +366.59%, AOV +189.07%)
--   the top 10 customers made about 66% of the top 1% amount with ID in year 1
--     and about 77% in year 2: large orders depend on fewer customers

--- Summary of section 5

-- Analysis period: 2009-12 to 2011-11 (the same as in sections 2-4)
-- Orders: 38,595, orders amount 18,925,637.22 (control numbers)
--
-- Main conclusion:
--   the AOV growth (+5.97%) does not mean that customers buy more:
--   for orders of known customers AOV grew by only 1.00% and their amount fell by 2.19%;
--   the growth comes almost only from orders without customer ID (AOV +53.98%)
--
-- Order value distribution (5.1):
--   the typical order almost did not change: median 300.79 -> 302.72 (+0.64%)
--   the largest orders grew: P99 3,759.38 -> 4,311.48 (+14.69%)
--
-- Concentration (5.2):
--   10% of orders make almost half of the orders amount: 44.68% -> 47.18%
--   top 10% of orders: amount +7.40%; the other 90%: -2.89%
--
-- Orders without customer ID (5.3):
--   about 3% of the amount of ordinary orders, but 20-28% of the amount of large orders
--   two types of large orders without ID:
--     - very large wholesale orders (about 100-155 positions, 108-141 units per position):
--       two orders one week apart on Mondays in November of both years, with 82-93% the same products
--       inside each year - most likely one regular buyer without customer ID (interpretation)
--     - very wide baskets (673-1,106 positions, 3-7 units per position) in different months
--   all from the United Kingdom
--
-- Large orders of known customers (5.3):
--   the same few wholesale customers as in 3.4: 18102 (UK), 14646 (Netherlands),
--     14156 (EIRE), 12415 (Australia)
--   18102 and 14646 make 35-38% of the top 1% amount with customer ID
--   the top 10 customers: about 66% (year 1) -> 77% (year 2): concentration grew,
--     and fewer customers made the top 1% of orders (44 -> 34)
--
-- For the business:
--   the largest buyer is probably not registered in the system: the business cannot
--     follow him, plan for him or keep him
--   the growth of AOV and of the orders amount depends on orders without ID and on a few
--     wholesale customers; ordinary orders of known customers did not grow
--
-- Limitations:
--   "one buyer without ID" is an interpretation (dates, weekdays, similar baskets), not a fact
--   orders without customer ID cannot be linked to customers, so customer analysis (4.5, RFM)
--     does not include them

-------------------------------------------------------------------------------------------------------------------------------

-- 6. Seasonality

-- Analysis period: 2009-12 to 2011-11 (the same as in sections 2-5)
-- Revenue = NOT is_service (net), control numbers: 9,188,552.63 (year 1), 9,350,120.74 (year 2)
-- 6.2 and 6.3 use the orders amount (orders filter): when customers order and buy,
--   control numbers: 19,694 / 18,901 orders, 18,925,637.22 for both years (see 5.1)

--- 6.1 Monthly Seasonality: which months make the year?

-- Share of each calendar month in the revenue of its year, year 1 and year 2 side by side
-- GROUP BY month_num only: both years in one row, FILTER puts them into columns
-- ROLLUP adds the Total row; the share uses MAX(...) FILTER (WHERE month_num IS NULL) OVER ()
--   as the denominator, so the Total row is not added twice (the same as in 3.1)
-- ORDER BY month_num % 12: our year starts in December
-- share_change_pp = share in year 2 - share in year 1 (percentage points)

WITH y1_y2 AS (
	SELECT
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		EXTRACT(MONTH FROM invoice_date) AS month_num,
		line_amount
	FROM online_retail_clean
	WHERE NOT is_service AND invoice_date < '2011-12-01'
),

monthly AS (
	SELECT
		month_num,
		SUM(line_amount) FILTER (WHERE year = 'Y1') AS revenue_y1,
		SUM(line_amount) FILTER (WHERE year = 'Y2') AS revenue_y2
	FROM y1_y2
	GROUP BY ROLLUP (month_num)
)

SELECT
	COALESCE(month_num::text, 'Total') AS month,
	ROUND(revenue_y1, 2) AS revenue_y1,
	ROUND(100.0 * revenue_y1 / MAX(revenue_y1) FILTER (WHERE month_num IS NULL) OVER (), 2) AS revenue_y1_pct,
	ROUND(revenue_y2, 2) AS revenue_y2,
	ROUND(100.0 * revenue_y2 / MAX(revenue_y2) FILTER (WHERE month_num IS NULL) OVER (), 2) AS revenue_y2_pct,
	ROUND(100.0 * revenue_y2 / MAX(revenue_y2) FILTER (WHERE month_num IS NULL) OVER ()
		- 100.0 * revenue_y1 / MAX(revenue_y1) FILTER (WHERE month_num IS NULL) OVER (), 2) AS share_change_pp
FROM monthly
ORDER BY month_num IS NULL, month_num % 12;

-- Result:
--   Total: 9,188,552.63 and 9,350,120.74, the same as the control numbers (control check passed)
--   the changes of shares add up to 0.00
--
-- Conclusion:
--   strong seasonality: an even month would make 8.33% of the year
--   November is the strongest month: 15.24% (year 1) and 15.32% (year 2) of the revenue
--   September - November make 36.10% (year 1) and 37.53% (year 2) of the year:
--     more than a third of the revenue in three months (before Christmas)
--   February is the weakest month: 5.74% and 5.35%
--   the seasonal pattern is the same in both years (changes from -1.79 to +1.65 p.p.)
--   the largest changes: April -1.79 p.p. (fewer trading days in April 2011, see 2.3),
--     September +1.65 p.p.

--- 6.2 Days of the Week and Hours

-- Days of the week: when do customers order? (orders filter, not net revenue:
--   returns come on their own days and have nothing to do with ordering)
-- EXTRACT(ISODOW ...): 1 = Monday ... 7 = Sunday (for sorting); TO_CHAR(..., 'FMDay'): the name
-- Name of the day: MAX(day_name) inside the group; in the ROLLUP row MAX would return 'Wednesday',
--   so GROUPING(week_day) = 1 gives 'Total'
-- AOV = amount / orders; NULLIF protects from days without orders

WITH y1_y2 AS (
	SELECT
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		invoice,
		EXTRACT(ISODOW FROM invoice_date) AS week_day,
		TO_CHAR(invoice_date, 'FMDay') AS day_name,
		line_amount
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
),

by_week_day AS (
	SELECT
		week_day,
		CASE WHEN GROUPING(week_day) = 1 THEN 'Total' ELSE MAX(day_name) END AS day_name,
		COUNT(DISTINCT invoice) FILTER (WHERE year = 'Y1') AS orders_y1,
		SUM(line_amount) FILTER (WHERE year = 'Y1') AS amount_y1,
		COUNT(DISTINCT invoice) FILTER (WHERE year = 'Y2') AS orders_y2,
		SUM(line_amount) FILTER (WHERE year = 'Y2') AS amount_y2
	FROM y1_y2
	GROUP BY ROLLUP (week_day)
)

SELECT
	day_name,
	orders_y1,
	ROUND(100.0 * orders_y1 / MAX(orders_y1) FILTER (WHERE week_day IS NULL) OVER (), 2) AS orders_y1_pct,
	ROUND(amount_y1, 2) AS amount_y1,
	ROUND(100.0 * amount_y1 / MAX(amount_y1) FILTER (WHERE week_day IS NULL) OVER (), 2) AS amount_y1_pct,
	orders_y2,
	ROUND(100.0 * orders_y2 / MAX(orders_y2) FILTER (WHERE week_day IS NULL) OVER (), 2) AS orders_y2_pct,
	ROUND(amount_y2, 2) AS amount_y2,
	ROUND(100.0 * amount_y2 / MAX(amount_y2) FILTER (WHERE week_day IS NULL) OVER (), 2) AS amount_y2_pct,
	ROUND(100.0 * amount_y2 / MAX(amount_y2) FILTER (WHERE week_day IS NULL) OVER ()
		- 100.0 * amount_y1 / MAX(amount_y1) FILTER (WHERE week_day IS NULL) OVER (), 2) AS amount_share_change_pp,
	ROUND(amount_y1 / NULLIF(orders_y1, 0), 2) AS aov_y1,
	ROUND(amount_y2 / NULLIF(orders_y2, 0), 2) AS aov_y2
FROM by_week_day
ORDER BY week_day IS NULL, week_day;

-- Result:
--   Total: 19,694 / 18,901 orders, 9,382,827.42 / 9,542,809.79, AOV 476.43 / 504.88
--     (the same as in 5.1, control check passed)
--   Saturday: 30 orders in year 1 and 0 in year 2, all on one day, 2009-12-05
--     (see 1.5): the company does not trade on Saturdays
-- COUNT(DISTINCT invoice) by day: the days add up to the Total (19,694 / 18,901),
--   so no order has lines on two different days (unlike hours, see below)
--
-- Conclusion:
--   Thursday is the strongest day by orders (20.05% and 20.94%);
--     Tuesday and Thursday by amount (19-21%)
--   Sunday is a working day, but with smaller orders (AOV 365-380, the lowest)
--     and it lost weight: orders 2,619 -> 2,131, share of the amount 10.61% -> 8.17% (-2.45 p.p.)
--   AOV by day is affected by single large orders (see 5.3):
--     Monday has the highest AOV in year 1 (545.08) - the November orders without ID were on Mondays;
--     Tuesday AOV grew 494.97 -> 576.29 - the December 2010 orders without ID were on Tuesdays
--     (interpretation)


-- Hours of the day: when are orders placed?
-- One row = one order (CTE orders, GROUP BY invoice): the hour and the year by MIN(invoice_date),
--   because some invoices have lines with different times; with COUNT(DISTINCT invoice) by hour
--   such an order was counted in two hours and the cumulative share reached 100.01%
-- Cumulative share: SUM(...) OVER (ORDER BY order_hour ROWS UNBOUNDED PRECEDING),
--   FILTER (WHERE order_hour IS NOT NULL) keeps the Total row out of the running sum
-- The output column is called hour (text, because of 'Total'), so ORDER BY order_hour
--   uses the number from the CTE

WITH orders AS (
	SELECT
		invoice,
		CASE WHEN MIN(invoice_date) < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		EXTRACT(HOUR FROM MIN(invoice_date)) AS order_hour,
		SUM(line_amount) AS order_value
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
	GROUP BY invoice
),

by_hour AS (
	SELECT
		order_hour,
		COUNT(*) FILTER (WHERE year = 'Y1') AS orders_y1,
		SUM(order_value) FILTER (WHERE year = 'Y1') AS amount_y1,
		COUNT(*) FILTER (WHERE year = 'Y2') AS orders_y2,
		SUM(order_value) FILTER (WHERE year = 'Y2') AS amount_y2
	FROM orders
	GROUP BY ROLLUP (order_hour)
)

SELECT
	COALESCE(order_hour::text, 'Total') AS hour,
	orders_y1,
	ROUND(100.0 * orders_y1 / MAX(orders_y1) FILTER (WHERE order_hour IS NULL) OVER (), 2) AS orders_y1_pct,
	ROUND(100.0 * SUM(orders_y1) FILTER (WHERE order_hour IS NOT NULL)
			OVER (ORDER BY order_hour ROWS UNBOUNDED PRECEDING)
		/ MAX(orders_y1) FILTER (WHERE order_hour IS NULL) OVER (), 2) AS cum_orders_y1_pct,
	orders_y2,
	ROUND(100.0 * orders_y2 / MAX(orders_y2) FILTER (WHERE order_hour IS NULL) OVER (), 2) AS orders_y2_pct,
	ROUND(100.0 * SUM(orders_y2) FILTER (WHERE order_hour IS NOT NULL)
			OVER (ORDER BY order_hour ROWS UNBOUNDED PRECEDING)
		/ MAX(orders_y2) FILTER (WHERE order_hour IS NULL) OVER (), 2) AS cum_orders_y2_pct,
	ROUND(100.0 * amount_y1 / MAX(amount_y1) FILTER (WHERE order_hour IS NULL) OVER (), 2) AS amount_y1_pct,
	ROUND(100.0 * amount_y2 / MAX(amount_y2) FILTER (WHERE order_hour IS NULL) OVER (), 2) AS amount_y2_pct,
	ROUND(amount_y1 / NULLIF(orders_y1, 0), 2) AS aov_y1,
	ROUND(amount_y2 / NULLIF(orders_y2, 0), 2) AS aov_y2
FROM by_hour
ORDER BY order_hour IS NULL, order_hour;

-- Result:
--   Total: 19,694 / 18,901 orders; the cumulative share ends at 100.00% (control check passed)
--   orders from 7:00 to 20:00; at 6:00 only 1 order in two years
--   by 9:59: 8.72% / 10.46% of orders; by 15:59: 87.22% / 88.39%; by 16:59: 93.87% / 94.96%
--
-- Conclusion:
--   78.50% (year 1) and 77.93% (year 2) of orders are placed from 10:00 to 15:59;
--     the peak is 12:00 (16.03% and 16.13%); the pattern is the same in both years
--   for the business: a same-day dispatch cut-off at 17:00 would cover about 94-95% of orders
--   AOV of late hours grew in year 2: 15:00 439.43 -> 556.70, 17:00 517.50 -> 658.00,
--     18:00 456.05 -> 686.90 - the large orders without customer ID (see 5.3)
--     were placed at 15:00 - 18:00 (interpretation)
--   7:00 has a very high AOV (948.09 and 1,050.66), but only 47 and 29 orders

--- 6.3 Seasonal Products

-- Which products are sold mainly in one season, and how much do they make?
-- Orders amount (orders filter), not net revenue: seasonal products are often returned
--   after the season, which would distort the share of the season
-- Seasons inside our year (December - November): winter = Dec-Feb, spring = Mar-May,
--   summer = Jun-Aug, autumn = Sep-Nov
-- Seasonal product: more than 50% of its orders amount in one season
--   (an even product would have 25% in each season)
-- Only products sold in both years: a product sold only for a few months could look
--   "seasonal" because of its short life (see 4.4)
-- Only products with more than 30 orders: with fewer orders the share of a season can be random
--   (with more than 10 orders: 789 products and about 3.20 million - almost the same result)
-- Year status is a property of the product: GROUP BY stock_code only, seasons are columns (FILTER);
--   COALESCE(..., 0): a season without sales gives 0, not NULL
-- Peak season: the season with the largest share, GREATEST(...)
-- The shares are not rounded before the comparison (> 50% and GREATEST):
--   with rounded shares there were 647 seasonal products, without rounding 649

-- Query 1: list of seasonal products with the share of each season and the peak season,
--   sorted by the autumn share

WITH season AS (
	SELECT
		stock_code,
		description,
		invoice,
		CASE WHEN invoice_date < '2010-12-01' THEN 1 ELSE 0 END AS sold_y1,
		CASE WHEN invoice_date >= '2010-12-01' THEN 1 ELSE 0 END AS sold_y2,
		CASE 
			WHEN (invoice_date >= '2009-12-01' AND invoice_date < '2010-03-01')
					OR (invoice_date >= '2010-12-01' AND invoice_date < '2011-03-01') THEN 'winter'
			WHEN (invoice_date >= '2010-03-01' AND invoice_date < '2010-06-01')
					OR (invoice_date >= '2011-03-01' AND invoice_date < '2011-06-01') THEN 'spring'
			WHEN (invoice_date >= '2010-06-01' AND invoice_date < '2010-09-01')
					OR (invoice_date >= '2011-06-01' AND invoice_date < '2011-09-01') THEN 'summer'
			ELSE 'autumn'
		END AS season,
		line_amount
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
),

product_seasons AS (
	SELECT
		stock_code,
		MAX(description) AS description,
		COUNT(DISTINCT invoice) AS orders,
		SUM(line_amount) AS amount,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'winter'), 0) AS winter,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'spring'), 0) AS spring,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'summer'), 0) AS summer,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'autumn'), 0) AS autumn,
		CASE WHEN MAX(sold_y1) = 1 AND MAX(sold_y2) = 1 THEN 'both years'
			 WHEN MAX(sold_y1) = 1 THEN 'Y1 only'
			 ELSE 'Y2 only'
		END AS year_status
	FROM season
	GROUP BY stock_code
),

amount_pct AS (
	SELECT
		stock_code,
		description,
		orders,
		amount,
		winter,
		100.0 * winter / amount AS winter_pct,
		spring,
		100.0 * spring / amount AS spring_pct,
		summer,
		100.0 * summer / amount AS summer_pct,
		autumn,
		100.0 * autumn / amount AS autumn_pct,
		year_status
	FROM product_seasons
)

SELECT
	stock_code,
	description,
	orders,
	amount,
	winter,
	ROUND(winter_pct, 2) AS winter_pct,
	spring,
	ROUND(spring_pct, 2) AS spring_pct,
	summer,
	ROUND(summer_pct, 2) AS summer_pct,
	autumn,
	ROUND(autumn_pct, 2) AS autumn_pct,
	CASE GREATEST(winter_pct, spring_pct, summer_pct, autumn_pct)
			WHEN autumn_pct THEN 'autumn'
			WHEN winter_pct THEN 'winter'
			WHEN spring_pct THEN 'spring'
			ELSE 'summer'
	END AS peak_season,
	year_status
FROM amount_pct
WHERE orders > 30 AND year_status = 'both years' AND (winter_pct > 50 OR spring_pct > 50
				OR summer_pct > 50 OR autumn_pct > 50)
ORDER BY autumn_pct DESC;

-- Result: 649 products; the top autumn products are Christmas products
--   (e.g. CHRISTMAS METAL POSTCARD WITH BELLS 96.02%, SET OF 6 RIBBONS VINTAGE CHRISTMAS 94.38%,
--   WOODEN ADVENT CALENDAR RED 93.99%): the definition of a seasonal product works
--   examples of other seasons: winter - hot water bottles and Easter products;
--     summer - parasols, picnic baskets

-- Query 2: seasonal products by peak season
-- total_amount = SUM(amount) OVER () before the filter = the orders amount of all products
-- Two shares: of all orders amount and inside seasonal products

WITH season AS (
	SELECT
		stock_code,
		invoice,
		CASE WHEN invoice_date < '2010-12-01' THEN 1 ELSE 0 END AS sold_y1,
		CASE WHEN invoice_date >= '2010-12-01' THEN 1 ELSE 0 END AS sold_y2,
		CASE 
			WHEN (invoice_date >= '2009-12-01' AND invoice_date < '2010-03-01')
					OR (invoice_date >= '2010-12-01' AND invoice_date < '2011-03-01') THEN 'winter'
			WHEN (invoice_date >= '2010-03-01' AND invoice_date < '2010-06-01')
					OR (invoice_date >= '2011-03-01' AND invoice_date < '2011-06-01') THEN 'spring'
			WHEN (invoice_date >= '2010-06-01' AND invoice_date < '2010-09-01')
					OR (invoice_date >= '2011-06-01' AND invoice_date < '2011-09-01') THEN 'summer'
			ELSE 'autumn'
		END AS season,
		line_amount
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_cancellation AND NOT is_service AND 
			NOT is_stock_adjustment AND NOT is_zero_price AND NOT is_cancelled_order
),

product_seasons AS (
	SELECT
		stock_code,
		COUNT(DISTINCT invoice) AS orders,
		SUM(line_amount) AS amount,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'winter'), 0) AS winter,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'spring'), 0) AS spring,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'summer'), 0) AS summer,
		COALESCE(SUM(line_amount) FILTER (WHERE season = 'autumn'), 0) AS autumn,
		CASE WHEN MAX(sold_y1) = 1 AND MAX(sold_y2) = 1 THEN 'both years'
			 WHEN MAX(sold_y1) = 1 THEN 'Y1 only'
			 ELSE 'Y2 only'
		END AS year_status
	FROM season
	GROUP BY stock_code
),

amount_pct AS (
	SELECT
		stock_code,
		orders,
		amount,
		SUM(amount) OVER() AS total_amount,
		winter,
		100.0 * winter / amount AS winter_pct,
		spring,
		100.0 * spring / amount AS spring_pct,
		summer,
		100.0 * summer / amount AS summer_pct,
		autumn,
		100.0 * autumn / amount AS autumn_pct,
		year_status
	FROM product_seasons
),

season_products_by_conditions AS (
	SELECT
		stock_code,
		orders,
		amount,
		total_amount,
		winter,
		winter_pct,
		spring,
		spring_pct,
		summer,
		summer_pct,
		autumn,
		autumn_pct,
		CASE GREATEST(winter_pct, spring_pct, summer_pct, autumn_pct)
			WHEN autumn_pct THEN 'autumn'
			WHEN winter_pct THEN 'winter'
			WHEN spring_pct THEN 'spring'
			ELSE 'summer'
		END AS peak_season
	FROM amount_pct
	WHERE orders > 30 AND year_status = 'both years' AND (winter_pct > 50 OR spring_pct > 50
				OR summer_pct > 50 OR autumn_pct > 50)
),

summary AS (
	SELECT
		peak_season,
		COUNT(*) AS products,
		SUM(amount) AS amount,
		MAX(total_amount) AS total_amount
	FROM season_products_by_conditions
	GROUP BY ROLLUP (peak_season)
)

SELECT
	COALESCE(peak_season, 'Total seasonal') AS peak_season,
	products,
	ROUND(amount, 2) AS amount,
	ROUND(total_amount, 2) AS total_amount,
	-- share of all orders amount (all products, not only seasonal)
	ROUND(100.0 * amount / total_amount, 2) AS amount_pct_of_all_orders,
	-- share inside seasonal products
	ROUND(100.0 * amount / MAX(amount) FILTER (WHERE peak_season IS NULL) OVER (), 2) AS amount_pct_of_seasonal
FROM summary
ORDER BY peak_season IS NULL,
	CASE peak_season WHEN 'winter' THEN 1 WHEN 'spring' THEN 2 WHEN 'summer' THEN 3 ELSE 4 END;

-- Result:
--   total orders amount of all products: 18,925,637.22 (the same as in 5.1,
--     control check passed)
--
--   peak season   products   amount          % of all orders   % of seasonal
--   winter        145          264,147.15     1.40%            8.33%
--   spring        119          325,118.70     1.72%           10.25%
--   summer         36          153,993.32     0.81%            4.86%
--   autumn        349        2,427,523.37    12.83%           76.56%
--   total         649        3,170,782.54    16.75%          100.00%
--
-- Conclusion:
--   seasonal products make 16.75% of the orders amount; three quarters of them are
--     autumn (Christmas) products: 12.83% of all orders amount
--   the autumn peak of the business (36-38% of the year, see 6.1) is larger than the share of
--     autumn products: ordinary products are also bought more before Christmas
--   the peak is the time of wholesale purchase, not of the end customer:
--     Easter products peak in winter, Christmas products in September - November
--     (shops buy 1-3 months before the season; interpretation)
--   for the business: seasonal stock must be ready 1-3 months before the end-customer season

--- Summary of section 6

-- Analysis period: 2009-12 to 2011-11 (the same as in sections 2-5)
--
-- Main conclusion:
--   the business earns more than a third of the year in three months before Christmas
--     (September - November: 36.10% and 37.53% of the revenue), and the pattern is the same
--     in both years, so it can be planned
--
-- Months (6.1):
--   November is the strongest month (15.24% and 15.32% of the revenue),
--     February the weakest (5.74% and 5.35%); an even month would make 8.33%
--
-- Days and hours (6.2):
--   Tuesday and Thursday make the largest part of the orders amount (19-21% each)
--   the company does not trade on Saturdays (one exception, 2009-12-05, see 1.5);
--     Sunday is a working day with smaller orders, and it lost weight (-2.45 p.p.)
--   78.50% and 77.93% of orders are placed from 10:00 to 15:59, the peak is 12:00;
--     a same-day dispatch cut-off at 17:00 would cover about 94-95% of orders
--
-- Seasonal products (6.3):
--   649 seasonal products (more than 50% of the amount in one season) make 16.75% of the orders amount
--   autumn (Christmas) products are 76.56% of seasonal products and 12.83% of all orders amount
--   the autumn peak is larger than the share of autumn products: ordinary products are also bought
--     more before Christmas
--   the peak is the time of wholesale purchase: Easter products peak in winter,
--     Christmas products in September - November (interpretation)
--
-- For the business:
--   stock of seasonal and popular products must be ready 1-3 months before the end-customer season
--   staff and warehouse capacity are needed most in September - November,
--     on Tuesday and Thursday and from 10:00 to 16:00
--
-- Limitations:
--   only two years: the seasonal pattern is the same in both, but two years is a short history
--   a seasonal product is defined by a 50% threshold; with other thresholds the number changes

-------------------------------------------------------------------------------------------------------------------------------

--- 7. Returns

-- Analysis period: 2009-12 to 2011-11 (the same as in sections 2-6)
-- Gross sales: sales lines without service, stock adjustments and zero price,
--   including fully cancelled orders
-- All returns: cancellation lines (is_cancellation), negative amounts
-- Gross sales + all returns = net revenue (control: 18,538,673.38)
-- The cancellation lines of the fully cancelled orders have no flag (only the sale lines have
--   is_cancelled_order), so their amount is taken as minus the sales of these orders:
--   a fully cancelled order cancels its whole amount (see 1.4); the cancellation is within
--   24 hours, so the sale and its cancellation are in the same year
-- Real returns = all returns + sales of fully cancelled orders
-- Return rate (all) = all returns / gross sales;
--   return rate (real) = real returns / (gross sales - fully cancelled orders) = / orders amount (5.1)

--- 7.1 Return Rate

-- Check: fully cancelled orders in December 2011 (outside the period),
--   to reconcile the period with 327,153.30 in 1.4

SELECT
	SUM(line_amount) FILTER (WHERE is_cancelled_order) AS cancelled_orders_sales
FROM online_retail_clean
WHERE invoice_date >= '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price;

--  cancelled orders sales 168,550.96 in December 2011 (outside the period)

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),
	
sales_returns AS (
	SELECT
		COALESCE(year, 'Total') AS year,
		SUM(line_amount) FILTER (WHERE is_cancellation) AS all_returns,
		SUM(line_amount) FILTER(WHERE NOT is_cancellation) AS gross_sales,
		SUM(line_amount) FILTER (WHERE is_cancellation) + SUM(line_amount) FILTER (WHERE is_cancelled_order) 
														AS real_returns,
		SUM(line_amount) FILTER (WHERE is_cancelled_order) AS cancelled_orders_sales,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY ROLLUP(year)
)

SELECT
	year,
	ROUND(all_returns, 2) AS all_returns,
	ROUND(gross_sales, 2) AS gross_sales,
	ROUND(100.0 * ABS(all_returns) / gross_sales,2 ) AS return_rate_all,
	ROUND(cancelled_orders_sales, 2) AS cancelled_orders_sales,
	ROUND(real_returns, 2) AS real_returns,
	ROUND((gross_sales - cancelled_orders_sales), 2) AS orders_amount,
	ROUND(100.0 * ABS(real_returns) /  (gross_sales - cancelled_orders_sales),2 ) AS return_rate_real,
	ROUND(net_revenue, 2) AS net_revenue
FROM sales_returns
ORDER BY year = 'Total', year;

-- Result:
--   net revenue: 9,188,552.63 / 9,350,120.74 / 18,538,673.38 (control check passed)
--   cancelled orders in the period: 46,693.97 (year 1) + 111,908.37 (year 2) = 158,602.34;
--     327,153.30 in 1.4 is the whole dataset: + 168,550.96 in December 2011 (outside the period)
--
--                       Y1             Y2             Total
--   gross sales         9,429,521.39   9,654,718.16   19,084,239.56
--   orders amount       9,382,827.42   9,542,809.79   18,925,637.22
--   all returns         -240,968.76    -304,597.42    -545,566.18
--   return rate (all)   2.56%          3.15%          2.86%
--   real returns        -194,274.79    -192,689.05    -386,963.84
--   return rate (real)  2.07%          2.02%          2.04%
--
-- Conclusion:
--   the share of all returns grew (2.56% -> 3.15%) only because of fully cancelled orders
--     (46,693.97 -> 111,908.37)
--   real returns are stable: about 2% of orders amount in both years,
--     and slightly smaller in money (-194,274.79 -> -192,689.05)
--   returns are not a large problem for the business (interpretation);
--     fully cancelled orders grew

--- 7.2 Who Returns

-- Countries: which countries return the most?
-- The same filters and formulas as in 7.1, GROUP BY country instead of year
-- Real return rate for the whole period, and for each year (FILTER on each aggregate)
-- COALESCE(SUM(...), 0) on each SUM before adding them: a country without fully cancelled
--   orders gets NULL, and NULL + returns = NULL (first version: Spain had 0.00 real returns)
-- NULLIF in the yearly rates protects from a country without sales in one year
-- Threshold: orders amount >= 50,000 (WHERE in the outer query): in small countries
--   one order can change the rate a lot
-- Total = all countries, including countries below the threshold (ROLLUP counts all rows)
-- real_returns_share = share of all real returns, the Total row is the denominator (as in 6.1)
-- Sorted by return rate (real)

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		country,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),
	
sales_returns AS (
	SELECT
		COALESCE(country, 'Total') AS country,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0) AS all_returns,
		SUM(line_amount) FILTER (WHERE NOT is_cancellation) AS gross_sales,
		SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y1') AS gross_sales_y1,
		SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y2') AS gross_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS cancelled_orders_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS cancelled_orders_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS cancelled_orders_sales_y2,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY ROLLUP(country)
)

SELECT
	country,
	ROUND(all_returns, 2) AS all_returns,
	ROUND(gross_sales, 2) AS gross_sales,
	ROUND(100.0 * ABS(all_returns) / gross_sales, 2) AS return_rate_all,
	ROUND(cancelled_orders_sales, 2) AS cancelled_orders_sales,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(100.0 * real_returns
		/ MAX(real_returns) FILTER (WHERE country = 'Total') OVER (), 2) AS real_returns_share,
	ROUND(gross_sales - cancelled_orders_sales, 2) AS orders_amount,
	ROUND(100.0 * ABS(real_returns) / (gross_sales - cancelled_orders_sales), 2) AS return_rate_real,
	ROUND(100.0 * ABS(real_returns_y1)
		/ NULLIF(gross_sales_y1 - cancelled_orders_sales_y1, 0), 2) AS return_rate_real_y1,
	ROUND(100.0 * ABS(real_returns_y2)
		/ NULLIF(gross_sales_y2 - cancelled_orders_sales_y2, 0), 2) AS return_rate_real_y2,
	ROUND(net_revenue, 2) AS net_revenue
FROM sales_returns
WHERE gross_sales - cancelled_orders_sales >= 50000 OR country = 'Total'
ORDER BY country = 'Total', return_rate_real DESC;

-- Result:
--   Total: real returns -386,963.84, share 100.00%, orders amount 18,925,637.22
--     (the same as in 7.1, control check passed)
--   11 countries above the threshold; they make 97.44% of all real returns
--     (sum of real_returns_share), the countries below the threshold make 2.56%
--   fully cancelled orders only in 4 of 11 countries; United Kingdom 147,394.85 of 158,602.34
--
--   country          orders amount    real returns   share     rate     Y1       Y2
--   Spain               97,529.86     -12,910.41     3.34%    13.24%   21.37%    7.06%
--   Denmark             67,271.79      -4,067.10     1.05%     6.05%    7.92%    0.94%
--   France             303,542.51     -16,307.44     4.21%     5.37%   11.68%    0.88%
--   Germany            376,823.50      -8,536.02     2.21%     2.27%    2.22%    2.31%
--   Sweden              86,115.04      -1,735.97     0.45%     2.02%    0.63%    3.89%
--   EIRE               608,516.18     -12,232.12     3.16%     2.01%    1.46%    2.75%
--   United Kingdom  16,135,431.80    -314,885.62    81.37%     1.95%    1.84%    2.06%
--   Switzerland         94,046.89      -1,106.53     0.29%     1.18%    1.28%    1.10%
--   Australia          167,565.91      -1,216.26     0.31%     0.73%    1.13%    0.64%
--   Belgium             55,723.94        -385.98     0.10%     0.69%    0.65%    0.72%
--   Netherlands        538,047.04      -3,677.98     0.95%     0.68%    1.23%    0.15%
--   Total           18,925,637.22    -386,963.84   100.00%     2.04%    2.07%    2.02%
--
-- Conclusion:
--   the return rate of the company is the return rate of the United Kingdom:
--     81.37% of all real returns, rate 1.95% (Total 2.04%)
--   the highest rates are in Spain (13.24%), Denmark (6.05%) and France (5.37%),
--     but in all three the rate fell sharply in year 2: Spain 21.37% -> 7.06%,
--     Denmark 7.92% -> 0.94%, France 11.68% -> 0.88%
--     - a few large returns in year 1, not a constant problem (interpretation, checked below
--     by customers)
--   stable countries: Germany (2.22% -> 2.31%), Switzerland (1.28% -> 1.10%),
--     Belgium (0.65% -> 0.72%)
--   rate grew in year 2: Sweden 0.63% -> 3.89%, EIRE 1.46% -> 2.75%
--   Netherlands has the lowest rate (0.68%), although it is the third country by orders amount
--
-- Limitation:
--   yearly rates of small countries depend on single orders: Spain, Denmark and Sweden
--     have less than 100,000 of orders amount for two years


-- Query 2: top-10 customers by real returns (money)
-- GROUP BY customer_id only: 12 customers have two countries (see section 3),
--   STRING_AGG shows both countries and the customer is counted once
-- ROLLUP gives two rows with customer_id NULL: customers without ID (a real group in the data)
--   and Total (added by ROLLUP); GROUPING(customer_id) = 1 only in the Total row,
--   so row_type separates them: 'Customer', 'No ID', 'Total'
-- ROW_NUMBER with PARTITION BY row_type: only customers are ranked;
--   ORDER BY real_returns, customer_id: the most negative first, customer_id as tie-break
-- real_returns_share: the denominator is the real returns of the Total row
-- cumulative_share: running sum by rank (ROWS UNBOUNDED PRECEDING), only for customers;
--   window functions work after WHERE, but ranks 1-10 have no gaps, so the sum is correct
-- Yearly rates: 'no sales' when the customer has no sales in the year
--   (a rate from zero sales does not exist; 0.00 means the customer bought and did not return);
--   these two columns are text, for output only

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		customer_id,
		country,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),
	
sales_returns AS (
	SELECT
		customer_id,
		CASE WHEN GROUPING(customer_id) = 1 THEN 'Total'
			 WHEN customer_id IS NULL THEN 'No ID'
			 ELSE 'Customer'
		END AS row_type,
		CASE WHEN GROUPING(customer_id) = 1 THEN 'Total'
			 ELSE STRING_AGG(DISTINCT country, ', ' ORDER BY country)
		END AS country,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0) AS all_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation), 0) AS gross_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y1'), 0) AS gross_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y2'), 0) AS gross_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS cancelled_orders_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS cancelled_orders_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS cancelled_orders_sales_y2,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY ROLLUP(customer_id)
),

row_num AS (
	SELECT
		customer_id,
		row_type,
		country,
		all_returns,
		gross_sales,
		gross_sales_y1,
		gross_sales_y2,
		cancelled_orders_sales,
		cancelled_orders_sales_y1,
		cancelled_orders_sales_y2,
		real_returns,
		ROW_NUMBER() OVER (PARTITION BY row_type ORDER BY real_returns, customer_id) AS row_num_real_returns,
		real_returns_y1,
		real_returns_y2,
		net_revenue
	FROM sales_returns
)

SELECT
	customer_id,
	row_type,
	country,
	ROUND(all_returns, 2) AS all_returns,
	ROUND(gross_sales, 2) AS gross_sales,
	ROUND(100.0 * ABS(all_returns) / gross_sales, 2) AS return_rate_all,
	ROUND(cancelled_orders_sales, 2) AS cancelled_orders_sales,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(100.0 * real_returns
		/ MAX(real_returns) FILTER (WHERE row_type = 'Total') OVER (), 2) AS real_returns_share,
	CASE WHEN row_type = 'Customer' THEN
		ROUND(100.0 * SUM(real_returns) OVER (PARTITION BY row_type
					ORDER BY row_num_real_returns ROWS UNBOUNDED PRECEDING)
			/ MAX(real_returns) FILTER (WHERE row_type = 'Total') OVER (), 2)
	END AS cumulative_share,
	ROUND(gross_sales - cancelled_orders_sales, 2) AS orders_amount,
	ROUND(100.0 * ABS(real_returns) / NULLIF(gross_sales - cancelled_orders_sales, 0), 2) AS return_rate_real,
	COALESCE(ROUND(100.0 * ABS(real_returns_y1)
		/ NULLIF(gross_sales_y1 - cancelled_orders_sales_y1, 0), 2)::text, 'no sales') AS return_rate_real_y1,
	COALESCE(ROUND(100.0 * ABS(real_returns_y2)
		/ NULLIF(gross_sales_y2 - cancelled_orders_sales_y2, 0), 2)::text, 'no sales') AS return_rate_real_y2,
	ROUND(net_revenue, 2) AS net_revenue
FROM row_num
WHERE (row_type = 'Customer' AND row_num_real_returns <= 10) OR row_type IN ('No ID', 'Total')
ORDER BY CASE row_type WHEN 'Customer' THEN 1 WHEN 'No ID' THEN 2 ELSE 3 END,
	row_num_real_returns;

-- Result:
--   Total: -386,963.84, 100.00% (the same as in 7.1, control check passed)
--   No ID: real returns -6,631.39 (1.71% of all real returns), rate 0.27%
--     of 2,473,750.62 orders amount
--
--   customer  country          orders amount  real returns  share   cum.    rate     Y1        Y2
--   15749     United Kingdom      44,534.30   -22,998.40    5.94%   5.94%  51.64%   no sales  51.64%
--   14277     France              16,817.36   -12,829.34    3.32%   9.26%  76.29%   99.47%     6.20%
--   12454     Spain               16,459.78   -12,360.82    3.19%  12.45%  75.10%   68.30%   100.00%
--   16029     United Kingdom     107,013.27   -12,122.64    3.13%  15.59%  11.33%    0.59%    16.99%
--   12931     United Kingdom      80,199.92    -8,652.95    2.24%  17.82%  10.79%    0.37%    20.24%
--   17949     United Kingdom     104,282.44    -8,606.74    2.22%  20.05%   8.25%    7.88%     8.58%
--   14911     EIRE               257,425.33    -5,650.23    1.46%  21.51%   2.19%    1.97%     2.43%
--   14156     EIRE               303,256.43    -5,294.87    1.37%  22.87%   1.75%    1.30%     2.46%
--   13694     United Kingdom     192,410.53    -5,187.63    1.34%  24.22%   2.70%    2.35%     3.42%
--   17450     United Kingdom     237,056.77    -4,815.26    1.24%  25.46%   2.03%    0.00%     2.50%
--
-- Conclusion:
--   returns are not concentrated in a few customers: the top-10 make 25.46% of real returns
--   the top-3 are small customers who returned more than half of their purchases:
--     15749 (51.64%), 14277 (76.29%), 12454 (75.10%); together 12.45% of real returns
--   two UK customers started to return a lot in year 2: 16029 (0.59% -> 16.99%),
--     12931 (0.37% -> 20.24%)
--   large customers in the top-10 (14911, 14156, 13694, 17450) have a normal rate (1.75% - 2.70%):
--     they are in the top because they buy a lot
--   customers without ID almost do not return: 0.27% of their orders amount
--
-- Limitation:
--   the top is by money: it shows both small customers with a high rate
--     and large customers with a normal rate


-- Query 3: Spain, France and Denmark - is their high rate (Query 1) made by one customer?
-- Only the lines of these three countries; GROUP BY country, customer_id:
--   a customer with two countries (see section 3) counts each line in its own country
--   (correct here: the question is who makes the returns of the country)
-- total_real_returns_country = SUM(real_returns) OVER (PARTITION BY country):
--   the real returns of the country, the denominator of the share and the control number
-- ROW_NUMBER with PARTITION BY country, ORDER BY real_returns, customer_id: top-3 in each country

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		customer_id,
		country,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
		AND country IN ('Spain', 'France', 'Denmark')
),
	
sales_returns AS (
	SELECT
		country,
		customer_id,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0) AS all_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation), 0) AS gross_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y1'), 0) AS gross_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y2'), 0) AS gross_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS cancelled_orders_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS cancelled_orders_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS cancelled_orders_sales_y2,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY country, customer_id
),

total_by_country AS (
	SELECT
		country,
		customer_id,
		all_returns,
		gross_sales,
		gross_sales_y1,
		gross_sales_y2,
		cancelled_orders_sales,
		cancelled_orders_sales_y1,
		cancelled_orders_sales_y2,
		real_returns,
		SUM(real_returns) OVER(PARTITION BY country) AS total_real_returns,
		real_returns_y1,
		real_returns_y2,
		net_revenue,
		ROW_NUMBER() OVER (PARTITION BY country ORDER BY real_returns, customer_id) AS rn
	FROM sales_returns
)

SELECT
	country,
	customer_id,
	ROUND(all_returns, 2) AS all_returns,
	ROUND(gross_sales, 2) AS gross_sales,
	ROUND(100.0 * ABS(all_returns) / gross_sales, 2) AS return_rate_all,
	ROUND(cancelled_orders_sales, 2) AS cancelled_orders_sales,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(total_real_returns, 2) AS total_real_returns_country,
	ROUND(100.0 * real_returns / total_real_returns, 2) AS real_returns_share_by_country,
	ROUND(gross_sales - cancelled_orders_sales, 2) AS orders_amount,
	ROUND(100.0 * ABS(real_returns) / NULLIF(gross_sales - cancelled_orders_sales, 0), 2) AS return_rate_real,
	COALESCE(ROUND(100.0 * ABS(real_returns_y1)
		/ NULLIF(gross_sales_y1 - cancelled_orders_sales_y1, 0), 2)::text, 'no sales') AS return_rate_real_y1,
	COALESCE(ROUND(100.0 * ABS(real_returns_y2)
		/ NULLIF(gross_sales_y2 - cancelled_orders_sales_y2, 0), 2)::text, 'no sales') AS return_rate_real_y2,
	ROUND(net_revenue, 2) AS net_revenue
FROM total_by_country
WHERE rn <= 3
ORDER BY country, rn;

-- Result:
--   real returns by country: Denmark -4,067.10, France -16,307.44, Spain -12,910.41
--     (the same as in Query 1, control check passed)
--
--   country  customer  orders amount  real returns  share of country  rate     Y1        Y2
--   Denmark  13902        34,023.26    -3,648.00    89.70%           10.72%   10.72%    no sales
--   Denmark  12406         6,390.36      -318.15     7.82%            4.98%    6.17%     3.94%
--   Denmark  12429         5,460.43       -50.40     1.24%            0.92%    2.05%     0.00%
--   France   14277        16,817.36   -12,829.34    78.67%           76.29%   99.47%     6.20%
--   France   12643         7,849.42      -469.52     2.88%            5.98%    9.77%     0.00%
--   France   12678        32,595.18      -430.05     2.64%            1.32%    2.40%     0.25%
--   Spain    12454        16,459.78   -12,360.82    95.74%           75.10%   68.30%   100.00%
--   Spain    12597         3,195.22      -128.09     0.99%            4.01%    no sales  4.01%
--   Spain    12540        19,250.49       -91.20     0.71%            0.47%    0.00%     0.79%
--
-- Conclusion:
--   in each country one customer makes most of the real returns:
--     Spain 12454 95.74%, Denmark 13902 89.70%, France 14277 78.67%;
--     the second customer makes only 0.99% - 7.82%
--   the three customers are different:
--     France 14277 returned 99.47% of the year 1 purchases and 6.20% in year 2:
--       this explains the fall of the France rate (11.68% -> 0.88%, Query 1)
--     Spain 12454 returned a lot in both years (68.30%, 100.00%):
--       so the Spain rate stays high in year 2 (7.06%, Query 1)
--     Denmark 13902 had no sales in year 2: the Denmark rate fell (7.92% -> 0.94%)
--       because the customer left, not because customers returned less (interpretation)
--   the high rate of these countries is one customer, not the whole market
--     (interpretation: the rate of the country without this customer was not calculated)

-- Products: which products are returned the most?

-- Query 4: top-10 products by return rate (real)
-- GROUP BY ROLLUP(stock_code); GROUPING(stock_code) = 1 gives 'Total' for stock_code and description
--   (MAX(description) in the ROLLUP row would return a random name)
-- orders = sale invoices without fully cancelled orders (the same as in 5.1)
-- Threshold: more than 30 orders (the same as in 6.3): with fewer orders one return
--   can give a very high rate; the Total row also passes the threshold
-- returning_customers = how many different customers returned the product:
--   a high rate with 1 customer is a story of the customer, with many customers - of the product
-- return_rate_real is not rounded before ranking (as in 6.3); ROUND only in the output
-- ROW_NUMBER with PARTITION BY stock_code = 'Total': only products are ranked;
--   ORDER BY return_rate_real DESC, stock_code (tie-break)
-- rn_rate for Query 4 and rn_money for Query 5 are in the same CTE

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		stock_code,
		description,
		customer_id,
		invoice,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),
	
sales_returns AS (
	SELECT
		CASE WHEN GROUPING(stock_code) = 1 THEN 'Total'
			 ELSE stock_code
		END AS stock_code,
		CASE WHEN GROUPING(stock_code) = 1 THEN 'Total' ELSE MAX(description) END AS description,
		COUNT(DISTINCT customer_id) FILTER (WHERE is_cancellation) AS returning_customers,	
		COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_cancelled_order) AS orders,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0) AS all_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation), 0) AS gross_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y1'), 0) AS gross_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y2'), 0) AS gross_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS cancelled_orders_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS cancelled_orders_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS cancelled_orders_sales_y2,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY ROLLUP(stock_code)
),

product_rate AS (
	SELECT
		stock_code,
		description,
		returning_customers,
		orders,
		all_returns,
		gross_sales,
		gross_sales_y1,
		gross_sales_y2,
		cancelled_orders_sales,
		cancelled_orders_sales_y1,
		cancelled_orders_sales_y2,
		real_returns,
		100.0 * ABS(real_returns) / NULLIF(gross_sales - cancelled_orders_sales, 0) AS return_rate_real,
		real_returns_y1,
		real_returns_y2,
		net_revenue
	FROM sales_returns
	WHERE orders > 30
),

row_num AS (
	SELECT
		stock_code,
		description,
		returning_customers,
		orders,
		all_returns,
		gross_sales,
		gross_sales_y1,
		gross_sales_y2,
		cancelled_orders_sales,
		cancelled_orders_sales_y1,
		cancelled_orders_sales_y2,
		real_returns,
		return_rate_real,
		real_returns_y1,
		real_returns_y2,
		net_revenue,
		ROW_NUMBER() OVER (PARTITION BY stock_code = 'Total'
								ORDER BY return_rate_real DESC, stock_code) AS rn_rate,
		ROW_NUMBER() OVER (PARTITION BY stock_code = 'Total'
								ORDER BY real_returns, stock_code) AS rn_money
	FROM product_rate
)

SELECT
	stock_code,
	description,
	returning_customers,
	orders,
	ROUND(all_returns, 2) AS all_returns,
	ROUND(gross_sales, 2) AS gross_sales,
	ROUND(cancelled_orders_sales, 2) AS cancelled_orders_sales,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(return_rate_real, 2) AS return_rate_real,
	ROUND(100.0 * real_returns
		/ MAX(real_returns) FILTER (WHERE stock_code = 'Total') OVER (), 2) AS real_returns_share,
	ROUND(gross_sales - cancelled_orders_sales, 2) AS orders_amount,
	COALESCE(ROUND(100.0 * ABS(real_returns_y1)
		/ NULLIF(gross_sales_y1 - cancelled_orders_sales_y1, 0), 2)::text, 'no sales') AS return_rate_real_y1,
	COALESCE(ROUND(100.0 * ABS(real_returns_y2)
		/ NULLIF(gross_sales_y2 - cancelled_orders_sales_y2, 0), 2)::text, 'no sales') AS return_rate_real_y2,
	ROUND(net_revenue, 2) AS net_revenue
FROM row_num
WHERE rn_rate <= 10 OR stock_code = 'Total'
ORDER BY stock_code = 'Total', rn_rate;

-- Result:
--   Total: 2,422 returning customers, 38,595 orders (the same as in 5.1),
--     real returns -386,963.84, share 100.00%, rate 2.04% (control check passed)
--
--   code    description                          ret.cust  orders  orders amount  real returns  share   rate    Y1        Y2
--   79323B  BLACK CHERRY LIGHTS                     48        58       1,572.45     -1,557.20   0.40%  99.03%   99.00%   100.00%
--   23113   PANTRY CHOPPING BOARD                    5        52       5,806.43     -4,803.06   1.24%  82.72%   no sales  82.72%
--   79341   WILLOW BRANCH LIGHTS.                   22        79       4,423.69     -2,519.60   0.65%  56.96%   56.96%   no sales
--   79323G  GOLD CHERRY LIGHTS                      19        60       1,964.28     -1,074.85   0.28%  54.72%   54.72%   no sales
--   79323S  SILVER CHERRY LIGHTS                    19        55       2,024.37       -937.10   0.24%  46.29%   46.29%   no sales
--   90185C  BLACK DIAMANTE EXPANDABLE RING           5        32         271.96       -123.25   0.03%  45.32%   34.13%    61.77%
--   84919   L BLUE C/COVER W PINK/YELLOW FLOWER      5        43       1,619.84       -723.40   0.19%  44.66%   58.43%     0.00%
--   85006   SET 4 NURSERY DES ROUND BOXES            7        37       1,289.31       -564.40   0.15%  43.78%   45.81%     0.00%
--   22903   CALENDAR FAMILY FAVOURITES               1        75       2,024.32       -880.00   0.23%  43.47%   58.54%     0.00%
--   16047   POP ART PEN CASE & PENS                  1        31       1,056.40       -414.72   0.11%  39.26%   39.26%   no sales
--
-- Conclusion:
--   4 of the top-10 are lights, and many different customers returned them:
--     BLACK CHERRY LIGHTS 48 customers with 58 orders (99.03% - almost every buyer returned it),
--     WILLOW BRANCH LIGHTS 22, GOLD and SILVER CHERRY LIGHTS 19 each;
--     three of them have no sales in year 2 - probably taken off sale (interpretation)
--   PANTRY CHOPPING BOARD: a new product in year 2 with 82.72% returned, but only 5 customers
--   CALENDAR FAMILY FAVOURITES and POP ART PEN CASE: 1 returning customer -
--     a story of the customer, not of the product
--   products with the highest rate make little money: shares from 0.03% to 1.24%

-- Query 5: top-10 products by real returns (money)
-- The same CTEs as in Query 4, ranked by rn_money: ORDER BY real_returns, stock_code
--   (the most negative first); the same threshold (more than 30 orders) to compare with Query 4
-- cumulative_share: running sum by rn_money (ROWS UNBOUNDED PRECEDING), only for products
--   (PARTITION BY stock_code = 'Total' keeps the Total row out of the sum)

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		stock_code,
		description,
		customer_id,
		invoice,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),
	
sales_returns AS (
	SELECT
		CASE WHEN GROUPING(stock_code) = 1 THEN 'Total'
			 ELSE stock_code
		END AS stock_code,
		CASE WHEN GROUPING(stock_code) = 1 THEN 'Total' ELSE MAX(description) END AS description,
		COUNT(DISTINCT customer_id) FILTER (WHERE is_cancellation) AS returning_customers,	
		COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_cancelled_order) AS orders,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0) AS all_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation), 0) AS gross_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y1'), 0) AS gross_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y2'), 0) AS gross_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS cancelled_orders_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS cancelled_orders_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS cancelled_orders_sales_y2,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY ROLLUP(stock_code)
),

product_rate AS (
	SELECT
		stock_code,
		description,
		returning_customers,
		orders,
		all_returns,
		gross_sales,
		gross_sales_y1,
		gross_sales_y2,
		cancelled_orders_sales,
		cancelled_orders_sales_y1,
		cancelled_orders_sales_y2,
		real_returns,
		100.0 * ABS(real_returns) / NULLIF(gross_sales - cancelled_orders_sales, 0) AS return_rate_real,
		real_returns_y1,
		real_returns_y2,
		net_revenue
	FROM sales_returns
	WHERE orders > 30
),

row_num AS (
	SELECT
		stock_code,
		description,
		returning_customers,
		orders,
		all_returns,
		gross_sales,
		gross_sales_y1,
		gross_sales_y2,
		cancelled_orders_sales,
		cancelled_orders_sales_y1,
		cancelled_orders_sales_y2,
		real_returns,
		return_rate_real,
		real_returns_y1,
		real_returns_y2,
		net_revenue,
		ROW_NUMBER() OVER (PARTITION BY stock_code = 'Total'
								ORDER BY return_rate_real DESC, stock_code) AS rn_rate,
		ROW_NUMBER() OVER (PARTITION BY stock_code = 'Total'
								ORDER BY real_returns, stock_code) AS rn_money
	FROM product_rate
)

SELECT
	stock_code,
	description,
	returning_customers,
	orders,
	ROUND(all_returns, 2) AS all_returns,
	ROUND(gross_sales, 2) AS gross_sales,
	ROUND(cancelled_orders_sales, 2) AS cancelled_orders_sales,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(return_rate_real, 2) AS return_rate_real,
	ROUND(100.0 * real_returns
		/ MAX(real_returns) FILTER (WHERE stock_code = 'Total') OVER (), 2) AS real_returns_share,
	CASE WHEN stock_code <> 'Total' THEN
		ROUND(100.0 * SUM(real_returns) OVER (PARTITION BY stock_code = 'Total'
					ORDER BY rn_money ROWS UNBOUNDED PRECEDING)
			/ MAX(real_returns) FILTER (WHERE stock_code = 'Total') OVER (), 2)
	END AS cumulative_share,
	ROUND(gross_sales - cancelled_orders_sales, 2) AS orders_amount,
	COALESCE(ROUND(100.0 * ABS(real_returns_y1)
		/ NULLIF(gross_sales_y1 - cancelled_orders_sales_y1, 0), 2)::text, 'no sales') AS return_rate_real_y1,
	COALESCE(ROUND(100.0 * ABS(real_returns_y2)
		/ NULLIF(gross_sales_y2 - cancelled_orders_sales_y2, 0), 2)::text, 'no sales') AS return_rate_real_y2,
	ROUND(net_revenue, 2) AS net_revenue
FROM row_num
WHERE rn_money <= 10 OR stock_code = 'Total'
ORDER BY stock_code = 'Total', rn_money;

-- Result:
--   Total: the same as in Query 4 (control check passed)
--
--   code    description                          ret.cust  orders  orders amount  real returns  share  cum.    rate    Y1      Y2
--   22423   REGENCY CAKESTAND 3 TIER               193     3,851     323,386.45    -14,775.90  3.82%   3.82%   4.57%   4.13%    4.98%
--   85123A  WHITE HANGING HEART T-LIGHT HOLDER      98     5,390     256,753.20     -7,012.95  1.81%   5.63%   2.73%   1.11%    5.17%
--   21108   FAIRY CAKE FLANNEL ASSORTED COLOUR       3       596      25,215.15     -6,576.57  1.70%   7.33%  26.08%   0.31%   36.72%
--   79323W  WHITE CHERRY LIGHTS                    109       348      17,917.92     -6,290.30  1.63%   8.96%  35.11%  34.80%  no sales
--   23113   PANTRY CHOPPING BOARD                    5        52       5,806.43     -4,803.06  1.24%  10.20%  82.72%  no sales 82.72%
--   48185   DOORMAT FAIRY CAKE                       8       978      45,669.94     -4,678.68  1.21%  11.41%  10.24%   0.57%   19.15%
--   47566B  TEA TIME PARTY BUNTING                  10       872      27,405.75     -4,303.00  1.11%  12.52%  15.70%   5.44%   27.50%
--   22138   BAKING SET 9 PIECE RETROSPOT           181     1,868      44,574.45     -4,023.25  1.04%  13.56%   9.03%  17.17%    1.30%
--   79323P  PINK CHERRY LIGHTS                      78       264      13,657.13     -3,890.55  1.01%  14.56%  28.49%  28.15%  200.00%
--   21843   RETRO SPOT CAKE STAND                  113     1,500      62,559.40     -3,776.10  0.98%  15.54%   6.04%   6.37%    5.26%
--
-- Conclusion:
--   returns in money are spread across products: the top-10 make only 15.54% of real returns
--     (customers: 25.46%, Query 2)
--   two kinds of products in the top:
--     popular products with a normal rate - they are in the top because they sell a lot:
--       REGENCY CAKESTAND (4.57%, 3,851 orders), WHITE HANGING HEART (2.73%),
--       RETRO SPOT CAKE STAND (6.04%)
--     problem products with a high rate and many returning customers:
--       WHITE CHERRY LIGHTS (35.11%, 109 customers), PINK CHERRY LIGHTS (28.49%, 78 customers)
--   the rate grew in year 2: DOORMAT FAIRY CAKE 0.57% -> 19.15%, TEA TIME PARTY BUNTING
--     5.44% -> 27.50%, FAIRY CAKE FLANNEL 0.31% -> 36.72% (but only 3 customers)
--   Cherry lights are in both tops in 5 colours (B, G, S, W, P) - checked as a series below
--
-- Limitation:
--   the yearly rate compares returns of a year with sales of the same year: a product bought
--     in year 1 can be returned in year 2 (PINK CHERRY LIGHTS: 200.00% in year 2)

-- Cherry lights: is it a problem of the whole series?
-- Check 1: which codes have 'cherry lights' in the description (ILIKE - case is ignored)

SELECT
	CASE WHEN GROUPING(stock_code) = 1 THEN 'Total' ELSE stock_code END AS stock_code,
	CASE WHEN GROUPING(stock_code) = 1 THEN 'Total' ELSE MAX(description) END AS description,
	COUNT(*) AS lines
FROM online_retail_clean
WHERE description ILIKE '%cherry lights%'
GROUP BY ROLLUP (stock_code)
ORDER BY GROUPING(stock_code), stock_code;

-- Result: 7 codes, all 79323...: B, G, GR, LP, P, S, W (1,454 lines);
--   GREEN and LIGHT PINK were not in the tops

-- Check 2: all lines with stock_code 79323...

SELECT COUNT(*) AS lines
FROM online_retail_clean
WHERE stock_code LIKE '79323%';

-- Result: 1,470 lines - 16 more than in check 1

-- Check 3: the 16 lines with another description
--   (COALESCE(description, ''): NULL NOT ILIKE ... gives NULL, such lines would be lost)

SELECT
	stock_code,
	description,
	is_zero_price,
	is_stock_adjustment,
	is_cancellation,
	COUNT(*) AS lines,
	SUM(line_amount) AS amount
FROM online_retail_clean
WHERE stock_code LIKE '79323%'
	AND COALESCE(description, '') NOT ILIKE '%cherry lights%'
GROUP BY stock_code, description, is_zero_price, is_stock_adjustment, is_cancellation
ORDER BY stock_code;

-- Result: 'Unsaleable, destroyed.' (7 lines, one in each colour), empty description (8),
--   'sold as gold' (1); all with zero price and amount 0, excluded by the filters,
--   so the series can be defined by stock_code LIKE '79323%'
--   'Unsaleable, destroyed.' in all 7 colours: the stock of the whole series was written off

-- Query 6: Cherry lights (7 colours) against all other products
-- The series is defined by stock_code LIKE '79323%' (see checks 1-3)
-- orders_amount_share and real_returns_share: the share of the group in sales and in returns
-- returning_customers and orders of the two groups add up to more than Total:
--   one customer can return both, one order can contain both (COUNT DISTINCT)

WITH line_amount_by_year AS (
	SELECT 
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		CASE WHEN stock_code LIKE '79323%' THEN 'Cherry lights' ELSE 'Other products'
		END AS product_group,
		stock_code,
		customer_id,
		invoice,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),

sales_returns AS (
	SELECT
		CASE WHEN GROUPING(product_group) = 1 THEN 'Total' ELSE product_group
		END AS product_group,
		COUNT(DISTINCT stock_code) AS products,
		COUNT(DISTINCT customer_id) FILTER (WHERE is_cancellation) AS returning_customers,
		COUNT(DISTINCT invoice) FILTER (WHERE NOT is_cancellation AND NOT is_cancelled_order) AS orders,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation), 0) AS gross_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y1'), 0) AS gross_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND year = 'Y2'), 0) AS gross_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS cancelled_orders_sales,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS cancelled_orders_sales_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS cancelled_orders_sales_y2,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2,
		SUM(line_amount) AS net_revenue
	FROM line_amount_by_year
	GROUP BY ROLLUP(product_group)
)

SELECT
	product_group,
	products,
	returning_customers,
	orders,
	ROUND(gross_sales - cancelled_orders_sales, 2) AS orders_amount,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(100.0 * real_returns
		/ MAX(real_returns) FILTER (WHERE product_group = 'Total') OVER (), 2) AS real_returns_share,
	ROUND(100.0 * (gross_sales - cancelled_orders_sales)
		/ MAX(gross_sales - cancelled_orders_sales) FILTER (WHERE product_group = 'Total') OVER (), 2)
		AS orders_amount_share,
	ROUND(100.0 * ABS(real_returns) / NULLIF(gross_sales - cancelled_orders_sales, 0), 2) AS return_rate_real,
	COALESCE(ROUND(100.0 * ABS(real_returns_y1)
		/ NULLIF(gross_sales_y1 - cancelled_orders_sales_y1, 0), 2)::text, 'no sales') AS return_rate_real_y1,
	COALESCE(ROUND(100.0 * ABS(real_returns_y2)
		/ NULLIF(gross_sales_y2 - cancelled_orders_sales_y2, 0), 2)::text, 'no sales') AS return_rate_real_y2,
	ROUND(net_revenue, 2) AS net_revenue
FROM sales_returns
ORDER BY CASE product_group WHEN 'Cherry lights' THEN 1 WHEN 'Other products' THEN 2 ELSE 3 END;

-- Result:
--   Total: 4,738 products, 38,595 orders, orders amount 18,925,637.22, real returns -386,963.84
--     (the same as in 4.4, 5.1 and 7.1, control check passed)
--   148 + 2,398 = 2,546 returning customers against 2,422 in Total: 124 customers returned both;
--     548 + 38,583 = 39,131 orders against 38,595: 536 orders contained both
--
--   group           products  ret.cust  orders  orders amount   real returns  % of sales  % of returns  rate    Y1      Y2
--   Cherry lights       7       148        548      48,652.30    -17,446.90     0.26%        4.51%      35.86%  35.59%  200.00%
--   Other products  4,731     2,398     38,583  18,876,984.92   -369,516.94    99.74%       95.49%       1.96%   1.90%    2.02%
--   Total           4,738     2,422     38,595  18,925,637.22   -386,963.84   100.00%      100.00%       2.04%   2.07%    2.02%
--
-- Conclusion:
--   one series of 7 products makes 0.26% of sales but 4.51% of all real returns;
--     its rate is 35.86% against 1.96% for all other products
--   it is a problem of the product, not of one customer: 148 different customers returned it
--   three signs of a quality problem: many customers returned it, sales stopped in year 2,
--     the stock of all 7 colours was written off as 'Unsaleable, destroyed.' (interpretation)
--   without this series the return rate of the company would be 1.96% instead of 2.04%
--
-- Limitation:
--   the yearly rate compares returns of a year with sales of the same year: Cherry lights
--     were sold in year 1 and returned in year 2, so year 2 shows 200.00%


--- 7.3 When Are Products Returned?

-- Part 1: months - is there a season of returns?

-- Query 1: share of each month in the real returns of its year against its share in sales
-- The same filters and formulas as in 7.1; months in rows, years in columns (FILTER),
--   ROLLUP for Total, ORDER BY month_num % 12 (our year starts in December, as in 6.1)
-- Orders amount = sales lines without fully cancelled orders
--   (NOT is_cancellation AND NOT is_cancelled_order = gross sales - cancelled orders in 7.1)
-- No return rate by month: a month also has returns of purchases from earlier months;
--   the share in returns is compared with the share in sales instead
-- CTE shares: unrounded shares, so the difference is counted without repeating the formulas
-- diff_pp = share in returns - share in sales: a plus means more returns than the month's sales

WITH y1_y2 AS (
	SELECT
		CASE WHEN invoice_date < '2010-12-01' THEN 'Y1' ELSE 'Y2'
		END AS year,
		EXTRACT(MONTH FROM invoice_date) AS month_num,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
),

monthly AS (
	SELECT
		month_num,
		-- orders amount = sales without fully cancelled orders
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND NOT is_cancelled_order
			AND year = 'Y1'), 0) AS orders_amount_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE NOT is_cancellation AND NOT is_cancelled_order
			AND year = 'Y2'), 0) AS orders_amount_y2,
		-- real returns = all returns + sales of fully cancelled orders
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y1'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y1'), 0) AS real_returns_y1,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation AND year = 'Y2'), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order AND year = 'Y2'), 0) AS real_returns_y2
	FROM y1_y2
	GROUP BY ROLLUP (month_num)
),

shares AS (
	SELECT
		month_num,
		orders_amount_y1,
		100.0 * orders_amount_y1
			/ MAX(orders_amount_y1) FILTER (WHERE month_num IS NULL) OVER () AS sales_share_y1,
		real_returns_y1,
		100.0 * real_returns_y1
			/ MAX(real_returns_y1) FILTER (WHERE month_num IS NULL) OVER () AS returns_share_y1,
		orders_amount_y2,
		100.0 * orders_amount_y2
			/ MAX(orders_amount_y2) FILTER (WHERE month_num IS NULL) OVER () AS sales_share_y2,
		real_returns_y2,
		100.0 * real_returns_y2
			/ MAX(real_returns_y2) FILTER (WHERE month_num IS NULL) OVER () AS returns_share_y2
	FROM monthly
)

SELECT
	COALESCE(month_num::text, 'Total') AS month,
	ROUND(orders_amount_y1, 2) AS orders_amount_y1,
	ROUND(sales_share_y1, 2) AS sales_share_y1,
	ROUND(real_returns_y1, 2) AS real_returns_y1,
	ROUND(returns_share_y1, 2) AS returns_share_y1,
	ROUND(returns_share_y1 - sales_share_y1, 2) AS diff_pp_y1,
	ROUND(orders_amount_y2, 2) AS orders_amount_y2,
	ROUND(sales_share_y2, 2) AS sales_share_y2,
	ROUND(real_returns_y2, 2) AS real_returns_y2,
	ROUND(returns_share_y2, 2) AS returns_share_y2,
	ROUND(returns_share_y2 - sales_share_y2, 2) AS diff_pp_y2
FROM shares
ORDER BY month_num IS NULL, month_num % 12;

-- Result:
--   Total: orders amount 9,382,827.42 / 9,542,809.79, real returns -194,274.79 / -192,689.05
--     (the same as in 7.1, control check passed); all shares 100.00, diff 0.00
--
--   month   sales Y1  returns Y1  diff Y1   sales Y2  returns Y2  diff Y2
--   12       8.54%     9.93%      +1.40     8.11%     7.59%      -0.52
--   1        6.54%     3.77%      -2.77     6.22%     6.62%      +0.40
--   2        5.75%     6.27%      +0.53     5.33%     4.27%      -1.06
--   3        8.14%     4.66%      -3.48     7.22%     4.46%      -2.76
--   4        6.91%     4.72%      -2.19     5.40%    16.90%     +11.50
--   5        6.75%    12.66%      +5.91     7.77%     4.60%      -3.16
--   6        7.33%     7.77%      +0.44     7.73%     6.54%      -1.19
--   7        6.73%     7.28%      +0.55     7.22%     5.66%      -1.56
--   8        7.19%     5.60%      -1.59     7.56%     9.62%      +2.06
--   9        9.24%    11.53%      +2.30    10.80%     8.70%      -2.10
--   10      11.63%     9.55%      -2.08    11.46%    16.03%      +4.57
--   11      15.26%    16.25%      +0.99    15.20%     9.01%      -6.18
--
-- Conclusion:
--   December and January are not the months of returns (January 2010: 3.77% of returns
--     against 6.54% of sales)
--   in most months returns follow sales (diff within about +-3 p.p.)
--   three spikes: April 2011 (+11.50 p.p.), May 2010 (+5.91), October 2011 (+4.57) -
--     the same month is not a spike in the other year, so it is not a season (checked below)
--   November 2011 has few returns (9.01% against 15.20% of sales): returns of November
--     purchases can come in December 2011, outside the period (interpretation)

-- Query 2: who made the spikes? Top-5 customers in each spike month
-- TO_CHAR(invoice_date, 'YYYY-MM'): a month of a given year
-- Real returns by customer (the same formula): fully cancelled orders net out to 0
--   and do not look like large returns
-- month_real_returns = SUM(real_returns) OVER (PARTITION BY year_month): the control number
-- returned_products = how many different products the customer returned

WITH spike_months AS (
	SELECT
		TO_CHAR(invoice_date, 'YYYY-MM') AS year_month,
		customer_id,
		country,
		stock_code,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
		AND TO_CHAR(invoice_date, 'YYYY-MM') IN ('2010-05', '2011-04', '2011-10')
),

by_customer AS (
	SELECT
		year_month,
		customer_id,
		STRING_AGG(DISTINCT country, ', ' ORDER BY country) AS country,
		COUNT(DISTINCT stock_code) FILTER (WHERE is_cancellation) AS returned_products,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns
	FROM spike_months
	GROUP BY year_month, customer_id
),

ranked AS (
	SELECT
		*,
		SUM(real_returns) OVER (PARTITION BY year_month) AS month_real_returns,
		ROW_NUMBER() OVER (PARTITION BY year_month ORDER BY real_returns, customer_id) AS rn
	FROM by_customer
)

SELECT
	year_month,
	customer_id,
	country,
	returned_products,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(month_real_returns, 2) AS month_real_returns,
	ROUND(100.0 * real_returns / month_real_returns, 2) AS share_of_month
FROM ranked
WHERE rn <= 5
ORDER BY year_month, rn;

-- Result:
--   month_real_returns: -24,588.70 (2010-05), -32,571.08 (2011-04), -30,895.49 (2011-10),
--     the same as in Query 1 (control check passed)
--
--   month    customer  country         products  real returns  share of month
--   2010-05  16077     United Kingdom      1       -1,700.40      6.92%
--   2010-05  15061     United Kingdom      2         -899.40      3.66%
--   2010-05  13694     United Kingdom      1         -864.00      3.51%
--   2011-04  15749     United Kingdom      5      -22,998.40     70.61%
--   2011-04  12755     Japan               1       -1,591.20      4.89%
--   2011-04  13694     United Kingdom      5         -933.92      2.87%
--   2011-10  16029     United Kingdom     15      -11,816.64     38.25%
--   2011-10  12454     Spain              15       -3,528.34     11.42%
--   2011-10  12607     USA               101       -1,579.51      5.11%
--
-- Conclusion:
--   April 2011 is one customer: 15749 made 70.61% of the month's returns; -22,998.40 is
--     all his real returns for the period (Query 2 in 7.2) - he returned everything in one month
--   October 2011 is two customers: 16029 (38.25%) and 12454 (11.42%), both in the top-4
--     of 7.2; 16029's rate grew from 0.59% to 16.99% in year 2
--   May 2010 has no large customer (the largest makes 6.92%): checked by products below

-- Query 3: which products were returned in May 2010? Top-10
-- The same logic as Query 2, GROUP BY stock_code; returning_customers = how many
--   different customers returned the product in this month
-- cumulative_share: running sum by rank (ROWS UNBOUNDED PRECEDING)

WITH spike_month AS (
	SELECT
		TO_CHAR(invoice_date, 'YYYY-MM') AS year_month,
		customer_id,
		stock_code,
		description,
		line_amount,
		is_cancellation,
		is_cancelled_order
	FROM online_retail_clean
	WHERE invoice_date < '2011-12-01' AND NOT is_service AND NOT is_stock_adjustment AND NOT is_zero_price
		AND TO_CHAR(invoice_date, 'YYYY-MM') = '2010-05'
),

by_product AS (
	SELECT
		year_month,
		stock_code,
		MAX(description) AS description,
		COUNT(DISTINCT customer_id) FILTER (WHERE is_cancellation) AS returning_customers,
		COALESCE(SUM(line_amount) FILTER (WHERE is_cancellation), 0)
			+ COALESCE(SUM(line_amount) FILTER (WHERE is_cancelled_order), 0) AS real_returns
	FROM spike_month
	GROUP BY year_month, stock_code
),

ranked AS (
	SELECT
		*,
		SUM(real_returns) OVER () AS month_real_returns,
		ROW_NUMBER() OVER (ORDER BY real_returns, stock_code) AS rn
	FROM by_product
)

SELECT
	year_month,
	stock_code,
	description,
	returning_customers,
	ROUND(real_returns, 2) AS real_returns,
	ROUND(month_real_returns, 2) AS month_real_returns,
	ROUND(100.0 * real_returns / month_real_returns, 2) AS share_of_month,
	ROUND(100.0 * SUM(real_returns) OVER (ORDER BY rn ROWS UNBOUNDED PRECEDING)
		/ month_real_returns, 2) AS cumulative_share
FROM ranked
WHERE rn <= 10
ORDER BY rn;

-- Result:
--   month_real_returns -24,588.70 (the same as in Query 1, control check passed)
--
--   code     description                  customers  real returns  share   cum.
--   79323W   WHITE CHERRY LIGHTS              68      -4,226.70   17.19%  17.19%
--   79323P   PINK CHERRY LIGHTS               41      -2,332.00    9.48%  26.67%
--   79341    WILLOW BRANCH LIGHTS.            14      -2,202.90    8.96%  35.63%
--   79323LP  LIGHT PINK CHERRY LIGHTS         31      -1,523.90    6.20%  41.83%
--   79323B   BLACK CHERRY LIGHTS              29        -994.90    4.05%  45.88%
--   47587A   PINK FAIRY CAKE COASTER           1        -864.00    3.51%  49.39%
--   47566B   TEA TIME PARTY BUNTING            3        -792.90    3.22%  52.61%
--   21843    RETRO SPOT CAKE STAND            11        -746.30    3.04%  55.65%
--   79323G   GOLD CHERRY LIGHTS               13        -631.75    2.57%  58.22%
--   79323GR  GREEN CHERRY LIGHTS              18        -611.20    2.49%  60.70%
--
-- Conclusion:
--   May 2010 is a wave of returns of the Cherry lights series: 6 of 7 colours are in the top-10,
--     returned by many different customers (WHITE 68, PINK 41, LIGHT PINK 31);
--     the 6 colours make 41.98% of the month's returns, with WILLOW BRANCH LIGHTS 50.94%
--     (sums of share_of_month)
--   this connects with 7.2: a problem series, mass returns in May 2010, no sales in year 2,
--     the stock written off (interpretation)
--
-- Main conclusion of part 1:
--   there is no season of returns: returns follow sales; the three spikes are single events -
--     a problem product (May 2010) and single customers (April and October 2011)
--
-- Limitation:
--   a fully cancelled order counts in the month of the sale; the cancellation is within 24 hours,
--     so it can move to the next month only at the end of a month (a few cases)
--   the time between purchase and return is not analysed: a return line has no link
--     to the purchase it returns

--- Summary of section 7

-- Analysis period: 2009-12 to 2011-11 (the same as in sections 2-6)
--
-- Main conclusion:
--   returns are not a large problem for the business: real returns are stable,
--     about 2% of orders amount in both years (2.07% and 2.02%);
--   high return rates are made by single events, not by countries, seasons or the assortment:
--     one problem product series and a few customers
--
-- Return rate (7.1):
--   the share of all returns grew (2.56% -> 3.15%) only because of fully cancelled orders
--     (46,693.97 -> 111,908.37); real returns: 2.07% -> 2.02%
--
-- Who returns (7.2):
--   countries: United Kingdom makes 81.37% of real returns with a rate of 1.95%;
--     the highest rates are in Spain (13.24%), Denmark (6.05%) and France (5.37%),
--     but in each of them one customer makes most of the returns (95.74%, 89.70%, 78.67%)
--   customers: returns are spread - the top-10 customers make 25.46% of real returns;
--     the top-3 are small customers who returned more than half of their purchases;
--     customers without ID almost do not return (0.27%)
--   products: the top-10 by money make 15.54% of real returns, mostly popular products
--     with a normal rate;
--     the exception is the Cherry lights series (7 colours): 0.26% of sales but 4.51% of
--     real returns, rate 35.86% against 1.96% for all other products, returned by 148 customers;
--     sales stopped in year 2 and the stock of all colours was written off
--     as 'Unsaleable, destroyed.' - a quality problem of the series (interpretation)
--
-- When (7.3):
--   there is no season of returns: in most months returns follow sales
--   the three spikes are single events:
--     May 2010 - Cherry lights (6 colours make 41.98% of the month's returns);
--     April 2011 - one customer (15749, 70.61% of the month);
--     October 2011 - two customers (16029 38.25%, 12454 11.42%)
--
-- For the business:
--   follow the return rate of each product, especially new series: Cherry lights were
--     returned by many different customers - such a signal can be seen early (interpretation)
--   follow customers whose return rate grows (16029: 0.59% -> 16.99%) and talk to them
--   fully cancelled orders grew (46,693.97 -> 111,908.37): the reasons of
--     cancellations should be checked (interpretation)
--
-- Limitations:
--   the cancellation lines of fully cancelled orders have no flag: their amount is taken
--     as minus the sales of these orders (see the header of section 7)
--   the yearly rate compares returns of a year with sales of the same year: a product bought
--     in year 1 can be returned in year 2 (Cherry lights: 200.00% in year 2)
--   returns of customers without ID cannot be linked to a customer
--   the time between purchase and return is not analysed: a return line has no link
--     to the purchase it returns

--- 8. Business Recommendations

-- Based on the summaries of sections 2-7; the numbers are from these sections
--
-- Priority:
--   1 and 2 first: regular customers and the core assortment make the largest part
--     of the revenue, and both are shrinking;
--   3 and 4 are risks to manage: growth and international sales depend on a few buyers;
--   5 is a planning task; 6 and 7 are about returns, which are about 2% of sales

-- 1. Keep the regular customers (section 4)
--   866 customers with ID who bought both in the first and in the last 3 months of the period
--     make 49.76% of the revenue in year 1 and 43.03% in year 2:
--     the total revenue grew by 1.76%, but their revenue fell by 12.01%;
--     they also buy a narrower assortment (median 87 -> 73 products, -16.09%)
--   -> a personal manager for them; offers on products they stopped buying

-- 2. Review the old core assortment (section 4)
--   products sold during the whole period (from the first to the last 3 months, 1,937 products)
--     fell by 20.42% (like-for-like); growth comes from new products;
--     the fall is spread across many products (80% of the fall from 592 of 2,119 falling products)
--   -> split the 592 products by the reason of the fall: taken off sale, fewer customers buy them,
--     a higher price, replaced by a new product; ask for stock data to find out-of-stock products;
--     a separate action for each group

-- 3. Find the large buyer without customer ID (section 5)
--   the growth of the orders amount (+1.71%) and AOV (+5.97%) comes from orders without customer ID:
--     with ID the orders amount fell by 2.19% and AOV grew only +1.00%;
--     without ID the orders amount grew by 32.14% and AOV by 53.98%;
--     the same large November orders repeat in both years
--     (interpretation: one regular buyer without an account)
--   -> find out who places these orders (invoices, delivery data) and register the buyer:
--     without ID his sales cannot be planned or kept

-- 4. Reduce the dependence on a few international customers (section 3)
--   three customers make 35.04% of the international revenue (2,718,127.20):
--     14646 (Netherlands) 18.82%, 14156 (EIRE) 10.96%, 12415 (Australia) 5.26%;
--     in the Netherlands one customer makes 95.72% of the country's revenue,
--     in Australia 86.03% (in the United Kingdom the largest customer makes only 3.58%)
--   -> a personal manager and special conditions for these customers;
--     find new customers in these countries, so one lost customer does not mean a lost market

-- 5. Prepare for September - November (section 6)
--   these three months make 36.10% (year 1) and 37.53% (year 2) of the revenue;
--     Christmas products peak in autumn
--   -> seasonal stock 1-3 months before the season; more staff on Tuesday and Thursday
--     and from 10:00 to 16:00

-- 6. Control the quality of product series (section 7)
--   Cherry lights (7 colours): 0.26% of sales but 4.51% of real returns, 148 customers
--     returned them, the stock was written off
--   -> follow the return rate of each product from the first weeks of sales:
--     many different customers returning one product is an early signal

-- 7. Follow return rates of customers and the reasons of cancelled orders (section 7)
--   real returns are stable (2.07% in year 1, 2.02% in year 2), but single customers make spikes,
--     and fully cancelled orders grew (46,693.97 -> 111,908.37)
--   -> talk to customers whose return rate grows; check why orders are cancelled