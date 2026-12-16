# Online Retail II: Sales Performance Analysis (SQL)

A learning SQL project on two years of transactions of a UK online store: what drives revenue,
how customers and the product range change, and where the business risks are.

## Why this project

I have 15 years of experience in sales of children's goods, toys and puzzles:
from sales manager to deputy director at manufacturers and distributors
(Dream Makers LLC, Toys Group LLC). I worked with wholesale customers and retail chains
in Ukraine and abroad. Now I am moving into data analytics. This is my learning project,
where I bring my business experience into work with data.

In my work, I had the same questions every day: what really drives company revenue,
how the presence of our products at customers changes over time,
and how much the business depends on large customers.
In this project, I checked these questions with data.

I chose the Kaggle dataset "Online Retail II UCI" because it is a similar business:
seasonal gift products, wholesale customers, returns and stock write-offs.

In my work with the data, I wanted to show how I go from a question to an answer:
I check every number, write down the limitations and say where to dig further.

## Key findings

**1. In year 2, the growth of the orders amount (+1.72%) and the average order value
(AOV, +5.99%) came from orders without a customer ID.**
With a customer ID, the orders amount fell by 2.18%, and AOV grew only by 1.01%.
Without a customer ID, the orders amount grew by 32.14%, and AOV by 53.98%.
Large orders without an ID are of two types that repeat (100-166 and 352-1,106 products
in one order): it looks like one regular buyer without an account (interpretation).
**Risk:** the growth depends on buyers the company cannot identify.

**2. Regular customers buy less.**
866 customers with an ID bought both in the first and in the last 3 months of the period:
about one in five active customers each year (20.44% and 20.18%).
Their share of revenue fell from 49.76% to 43.03%: total revenue grew by 1.77%,
but their revenue fell by 12.00%. They also buy a narrower range of products:
the median fell from 87 to 73 products (-16.09%).
**Risk:** the most stable part of the business is shrinking, and the growth comes from other customers.

**3. International sales depend on a few customers.**
Three customers make 35.04% of international revenue: 14646 (Netherlands) 18.82%,
14156 (EIRE) 10.96%, 12415 (Australia) 5.26%. In some countries, one customer is almost
the whole market: the Netherlands 95.72%, Australia 86.03%. For comparison, in the United Kingdom
the largest customer makes only 3.58%.
**Risk:** losing customer 14646 means losing almost the whole Dutch market
and 18.82% of international revenue.

**4. Growth comes from new products, while the old core range is shrinking.**
1,937 products sold during the whole period (from the first to the last 3 months)
lost 20.41% of their revenue: from 6,136,935.02 to 4,884,436.78.
The growth came from new products: 652 products launched in year 2 made 20.89% of its revenue.
The decline is spread across many products: of 3,137 products sold in both years,
2,119 sold less, and 592 of them (27.94%) make 80% of the decline.
**Risk:** to keep revenue, the company has to renew its range all the time,
because old products sell worse and worse (interpretation).

**5. Returns are not a problem for the business.**
Real returns are stable: 2.07% of the orders amount in year 1 and 2.02% in year 2.
Spikes come from single events, not from seasons or countries: one problem product series
(Cherry lights: 0.26% of sales but 4.51% of returns, returned by 148 customers)
and a few customers who returned large batches.

## Business recommendations

In order of priority (details and numbers in section 8 of the SQL file):

1. **Keep the regular customers:** a personal manager for them and offers on products they stopped buying.
2. **Review the old core range:** split the falling products by the reason of the fall
   (taken off sale, fewer customers, higher price, replaced by a new product, out of stock).
3. **Find the large buyer without a customer ID** and register them, so their sales can be planned.
4. **Reduce the dependence on a few international customers:** special conditions for them
   and new customers in the same countries.
5. **Prepare for September - November:** these three months make 36-38% of the year.
6. **Follow return rates** of products and customers to see problems early.

## Dataset

- Source: [Online Retail II UCI on Kaggle](https://www.kaggle.com/datasets/mashlyn/online-retail-ii-uci)
- A UK-based online store (no physical shops) that sells all-occasion gifts;
  many of its customers are wholesalers
- 1,067,371 rows of transactions from 1 December 2009 to 9 December 2011
- Original data: [UCI Machine Learning Repository](https://archive.ics.uci.edu/ml/datasets/online+retail+II)
  (provided by Dr. Daqing Chen)
- The data file is not in this repository: download it from Kaggle (link above)
  and put it into the `data/` folder
- Analysis period: December 2009 - November 2011, two comparable years:
  year 1 = Dec 2009 - Nov 2010, year 2 = Dec 2010 - Nov 2011

## Tools

PostgreSQL 16, pgAdmin 4

## Data preparation

- Duplicates: 34,335 exact duplicate rows (2.24% of revenue). Two thirds of them (22,523) come from
  1-9 December 2010, where the whole period is recorded twice. I found this period in the data
  and assumed the file was combined from two parts; the original UCI file confirmed it:
  it has two sheets, and their dates overlap from 1 to 9 December 2010.
  One copy of this period (22,523 rows) was removed
- Inside one sheet, these days also have 321 duplicate rows, the same as duplicates on other dates.
  All such possible duplicates (11,812 rows, 0.28% of revenue) are kept and flagged,
  because some of them may be real repeated additions
- All other issues are flagged, not deleted: returns, service lines (postage, fees),
  stock adjustments, zero-price lines, fully cancelled orders, rows without a customer ID
- Stock codes are normalised (letter case, extra spaces): 5,305 codes -> 5,131 products
- A separate flag for orders cancelled in full within 24 hours: without it, the number of orders
  and the average order value would be wrong
- A different filter for each metric: revenue excludes only service lines;
  orders exclude everything that is not a real purchase
- Main metrics:
  - **revenue** (net revenue) = sales minus returns, without service lines
  - **orders amount** = sales in real orders, without returns and fully cancelled orders
  - **AOV** (average order value) = orders amount / number of orders
- Control numbers in every section: each result is checked against the totals of earlier sections

## Project structure

| File | Content |
|---|---|
| `sql/01_analysis_cleaning_DATA_for_sales_performance.sql` | 1. Data quality checks and flags |
| `sql/02_sales_performance_analysis.sql` | 2. Sales over time, 3. Countries, 4. Products and range, 5. Orders, 6. Seasonality, 7. Returns, 8. Business recommendations |

## Limitations

- Only two years of data: the patterns are the same in both years, but the history is short
- Orders without a customer ID cannot be linked to a customer
- No stock, supply or price-list data: the reasons for sales changes can only be assumed
- A return line has no link to the purchase it returns

## How I used AI

I learned the tools on my own, and I used Claude as a mentor and reviewer
for feedback on my conclusions: what else to check and how to say it more precisely.
I thought about every comment and either accepted it or defended my own view.
For example, I insisted on a separate flag for orders that the customer cancelled in full
within 24 hours (327,153.30, or 82.31% of the amount of all full cancellations):
without it, these orders would count as real ones, and the number of orders
and the average order value would be wrong.
Another example: a query had to return the top 10 products, but it returned 4,738 rows.
I did not trust the result and found a bug in the PostgreSQL 16.11 query optimizer.

## Next steps

- RFM segmentation and cohort retention in BigQuery
- A Power BI dashboard: sales, customer segments, returns
- Statistics in Pandas: is the AOV growth real (with and without a customer ID)

## Contact

LinkedIn: [Olena Petrova](https://www.linkedin.com/in/olena-petrova-a75b14230/)