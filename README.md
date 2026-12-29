# Olist delivery performance: why orders arrive late, and what to fix first

A four-page Power BI report on 96,038 delivered orders from Olist, a Brazilian e-commerce marketplace (Jan 2017 – Aug 2018).
Every number on the report was recomputed from the raw CSVs in DuckDB with the same rules, so each claim can be checked.

![Overview page](reports/figures/01_overview.png)

## Key findings

1. **Late orders cost reviews.** 6.8% of delivered orders arrive after the promised date. Late orders average 2.27★ against 4.29★ for on-time orders,
   and 62.4% of them get a 1–2★ review, against 9.3% of on-time orders. Arriving early barely helps (4.20–4.33★); arriving 4–7 days late drops reviews to 2.10★.
2. **Three peak months produced 48% of all late orders.** Nov 2017, Feb 2018 and Mar 2018 account for 3,158 of 6,529 late orders. Carrier transit rose
   from 8–9 days in mid-2017 to 11–13 days in those months, while promised delivery times stayed around 23–25 days.
3. **Lateness is mainly a carrier problem.** Late orders take 33.9 days against 10.9 for on-time orders; 20 of the 23 extra days are carrier transit and 3 are
   seller dispatch. 72–78% of late orders were handed to the carrier by the seller's deadline.
4. **SP to RJ is the lane to fix.** 14.1% of its 8,156 orders arrived late: 598 more than the 6.8% rate predicts, the most of any route (next is SP to BA with 140). Transit takes 12.8 days against 4.8 within SP,
   while seller dispatch is about the same (3.3 vs 3.1 days).
5. **Late sellers get worse reviews.** Among the 423 sellers with 50+ delivered orders, those late on 15%+ of orders average 3.6★, against 4.2★ for those under 5% (r = −0.52).

## Recommendations

| Priority | Action | Late orders above benchmark | Extra 1–2★ reviews linked |
|---|---|---|---|
| 1 | Book extra carrier capacity before peak months and lengthen promises when transit times rise | ~1,740 | ~930 |
| 2 | Enforce the seller handoff deadline: 26.8% of orders handed over late arrived late, vs 5.6% handed over on time | ~1,150 | ~610 |
| 3 | Fix the SP to RJ carrier lane and set RJ promises from the 90th percentile of delivery time (29 days vs 26.9 promised) | ~600 | ~320 |

The levers overlap, so the rows are not additive. Review impact uses the gap in 1–2★ share between late and on-time orders: an association, not proof of cause.

## Report pages

| Page | Question it answers |
|---|---|
| [Overview](reports/figures/01_overview.png) | How often are orders late, when, and what does it do to reviews? |
| [Routes](reports/figures/02_routes.png) | Which seller-state to customer-state lanes are late? |
| [Sellers](reports/figures/03_sellers.png) | Is lateness a seller or a carrier problem, and which sellers stand out? |
| [Recommendations](reports/figures/04_recommendations.png) | What to fix first, and how big is each fix? |

![Recommendations page](reports/figures/04_recommendations.png)

## How the numbers were checked

Each page has a DuckDB script that rebuilds its numbers from the raw CSVs with the same rules as the Power BI model:

| Script | Checks |
|---|---|
| `sql/01_profile.sql` | Row counts, statuses and data problems that set the rules |
| `sql/02_check_totals.sql` | Overview cards |
| `sql/03_check_routes.sql` | Routes page |
| `sql/04_check_overview.sql` | Overview charts |
| `sql/05_check_sellers.sql` | Sellers page, seller-code uniqueness, handoff deadline |
| `sql/06_check_recommendations.sql` | Recommendations sizing |

Every measure, its DAX and its validated value is in [`reports/measures.md`](reports/measures.md). Validation caught three DAX bugs:
`BLANK() = FALSE()` is true (undelivered orders leaked into on-time averages), `BLANK() <= 2` is true (unreviewed orders counted as 1–2★),
and visual-level measure filters act on whole matrix rows, not cells.

## Data and rules

Source: [Olist Brazilian e-commerce public dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle, CC BY-NC-SA 4.0).
The profile and the seven rules are in [`reports/definitions.md`](reports/definitions.md). The main ones:

- Analysis window Jan 2017 – Aug 2018; the other months hold only 349 orders between them.
- Late = delivered after the estimated date, by calendar day. Delivery measures use delivered orders with valid dates only (166 orders with impossible timestamps are excluded).
- One review per order: the latest answered.
- An order's lateness counts for every seller in it (1,278 multi-seller orders).

## Repository layout

```
data/raw/            the 9 Olist CSVs (not committed, download from Kaggle)
sql/                 profile and DuckDB check scripts
src/check_totals.py  runs any check script and prints every result
powerbi/             olist_delivery.pbix and the report theme
reports/             definitions, measures and validation notes, page screenshots
```

## How to run

1. Download the dataset from Kaggle and put the 9 CSVs in `data/raw/`.
2. Install [uv](https://docs.astral.sh/uv/), then from the project root run `uv sync`.
3. Run a check, e.g. `uv run python src/check_totals.py sql/06_check_recommendations.sql`.
4. Open `powerbi/olist_delivery.pbix` in Power BI Desktop. Under Transform data → Edit parameters, set `RawPath` to your `data/raw` folder, then refresh.

## Limitations

- Review effects are associations; this data can't show that lateness causes low reviews.
- Seller names are anonymised in the dataset. The report shows the first 8 characters of each seller ID, which are unique across all 3,095 sellers.
- Multi-seller orders count against every seller in them.
- The seller handoff deadline (`shipping_limit_date`) is analysed in DuckDB only; it is not in the Power BI model.

## Tools

Python 3.12, DuckDB, pandas, uv, Power BI Desktop (Power Query, DAX).
Claude Code (an AI coding assistant) helped write the SQL, DAX and documentation; every number was checked against the data.
