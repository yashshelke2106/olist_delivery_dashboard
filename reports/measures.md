# DAX measures

All measures live in the `_Measures` table (moved there on 15 Dec 2026; its placeholder column is hidden). Order-level measures read `fact_orders` (one row per order);
seller, category and route measures read `fact_order_items` (one row per item) and count **distinct orders**, never rows.

Validated on 14 Dec 2026 against `sql/02_check_totals.sql` (DuckDB), with no slicers applied. Page-level checks are in `sql/03`–`05` (Sellers page added 15 Dec 2026).

## Order level (`fact_orders`)

| Measure | DAX | Meaning | Validated value |
|---|---|---|---|
| Orders | `COUNTROWS ( fact_orders )` | Orders purchased Jan 2017 – Aug 2018 | 99,092 |
| Delivered Orders | `CALCULATE ( [Orders], fact_orders[is_valid_delivery] = TRUE () )` | Delivered orders with valid dates | 96,038 |
| Late Orders | `CALCULATE ( [Orders], fact_orders[is_late] = TRUE () )` | Delivered after the estimated date (calendar day) | 6,529 |
| Late % | `DIVIDE ( [Late Orders], [Delivered Orders] )` | Share of delivered orders that were late | 6.80% |
| On-Time % | `1 - [Late %]` | Share of delivered orders on or before the promise | 93.20% |
| Avg Delivery Days | `AVERAGE ( fact_orders[delivery_days] )` | Purchase to delivery, delivered orders only | 12.49 |
| Avg Dispatch Days | `AVERAGE ( fact_orders[Dispatch Days] )` | Purchase to carrier handoff (seller side), delivered orders with a handoff date | 3.19 (late 6.01, on time 2.99) |
| Avg Transit Days | `AVERAGE ( fact_orders[Transit Days] )` | Carrier handoff to delivery (carrier side) | 9.29 (late 27.89, on time 7.94) |
| Avg Days Late (late orders) | `CALCULATE ( AVERAGE ( fact_orders[days_late] ), fact_orders[is_late] = TRUE () )` | How late a late order is, on average | |
| Promise Buffer (days) | `- AVERAGE ( fact_orders[days_late] )` | Days early versus the promise, on average | 11.80 |
| Avg Review | `AVERAGE ( fact_orders[review_score] )` | Latest review per order | |
| Avg Review (Delivered) | `CALCULATE ( [Avg Review], fact_orders[is_valid_delivery] = TRUE () )` | Review score of delivered orders only, so the blank Delivery Timing bucket (undelivered orders) drops out of the chart | 4.03 on the due date, 2.10 at 4–7 days late |
| Timing Color | `IF ( MAX ( fact_orders[Delivery Timing Order] ) >= 5, "#DC3C3D", "#8C8C8C" )` | Bar colour for the delivery-timing chart: red for late buckets, grey for early and on-time | |
| Avg Review On-Time | `CALCULATE ( [Avg Review], fact_orders[is_valid_delivery] = TRUE (), fact_orders[is_late] = FALSE () )` | Review score of on-time orders | 4.29 |
| Avg Review Late | `CALCULATE ( [Avg Review], fact_orders[is_late] = TRUE () )` | Review score of late orders | 2.27 |
| Review Gap | `[Avg Review On-Time] - [Avg Review Late]` | Stars lost when an order is late | 2.02 |
| Low Review % | `DIVIDE ( CALCULATE ( [Orders], fact_orders[review_score] <= 2, NOT ISBLANK ( fact_orders[review_score] ) ), CALCULATE ( [Orders], NOT ISBLANK ( fact_orders[review_score] ) ) )` | Share of reviewed orders scoring 1–2 stars | |
| Low Review % Late | `CALCULATE ( [Low Review %], fact_orders[is_late] = TRUE () )` | | 62.42% |
| Low Review % On-Time | `CALCULATE ( [Low Review %], fact_orders[is_valid_delivery] = TRUE (), fact_orders[is_late] = FALSE () )` | | 9.25% |
| Extra Low Reviews from Lateness | `[Late Orders] * ( [Low Review % Late] - [Low Review % On-Time] )` | 1–2 star reviews above the on-time rate (association, not proof of cause) | ~3,472 |

**BLANK = FALSE trap.** `is_late` is blank for undelivered orders, and in DAX `BLANK () = FALSE ()` is true.
A filter of `is_late = FALSE ()` alone therefore includes undelivered orders: it gave 4.21 instead of 4.29 for
`Avg Review On-Time` until `is_valid_delivery = TRUE ()` was added. The same guard is in `Low Review % On-Time`.

**BLANK <= 2 trap.** A blank `review_score` is treated as 0 in comparisons, so `review_score <= 2` alone also counts
orders with no review. It gave 3,592 instead of ~3,472 for `Extra Low Reviews from Lateness` until
`NOT ISBLANK ( fact_orders[review_score] )` was added to the numerator of `Low Review %`.

## Seller, category and route level (`fact_order_items`)

| Measure | DAX | Meaning | Validated value |
|---|---|---|---|
| GMV | `SUM ( fact_order_items[price] )` | Item value, excluding freight | 13,541,713 |
| Seller Delivered Orders | `CALCULATE ( DISTINCTCOUNT ( fact_order_items[order_id] ), fact_order_items[is_valid_delivery] = TRUE () )` | Distinct delivered orders | |
| Seller Late Orders | `CALCULATE ( DISTINCTCOUNT ( fact_order_items[order_id] ), fact_order_items[is_late] = TRUE () )` | Distinct late orders | |
| Seller Late % | `DIVIDE ( [Seller Late Orders], [Seller Delivered Orders] )` | Late rate for the seller, route or category in context | |
| Route Late % (50+ orders) | `IF ( [Seller Delivered Orders] >= 50, [Seller Late %] )` | Late rate for a seller-state to customer-state route; blank below 50 delivered orders, so tiny routes can't show 100% (a visual-level measure filter would act on whole rows, not cells) | SP to AL 23.8% (61 of 256), MA to SP 20.2% (25 of 124), SP to RJ 14.1% (1,152 of 8,156) |
| Excess Late Orders | `[Seller Late Orders] - [Seller Delivered Orders] * CALCULATE ( [Seller Late %], ALL ( dim_seller ) )` | Late orders above what the marketplace rate would predict; ranks sellers by fixable volume | top seller `4a3ca931…`: 1,770 delivered, 172 late, ~51.7 excess |
| Seller Avg Review | `AVERAGEX ( VALUES ( fact_order_items[order_id] ), CALCULATE ( MAX ( fact_order_items[review_score] ) ) )` | Average review per distinct order, not per item | |
| Seller Avg Dispatch | `AVERAGEX ( VALUES ( fact_order_items[order_id] ), CALCULATE ( MAX ( fact_order_items[Dispatch Days] ) ) )` | Average dispatch days per distinct order for the seller in context | `4a3ca931…` 2.7, `06a2c3af…` 5.0 |

Multi-seller orders (1,278) count against every seller in them; see `definitions.md`.

## Routes page checks

Recomputed with `sql/03_check_routes.sql` (run: `uv run python src/check_totals.py sql/03_check_routes.sql`). All match the report.

- 100 of 416 seller-state to customer-state routes have 50+ delivered orders; they hold 93,465 of 96,550 route-orders (97%).
  Route-orders exceed the 96,038 delivered orders because an order with sellers in two states sits on both routes.
- Worst rates: SP to AL 23.8% (61 of 256), RJ to CE 21.2% (11 of 52), MA to SP 20.2% (25 of 124), SP to MA 19.3% (94 of 487).
- Most late orders: SP to SP 1,426 at 4.6%, below the 6.8% marketplace rate (663 fewer late orders than that rate predicts);
  SP to RJ 1,152 at 14.1%, 598 more than the marketplace rate predicts. SP to RJ is the page headline.
- Late orders by customer state use `Late Orders` (order grain), not `Seller Late Orders`, so a multi-seller order counts once:
  SP 1,816 (27.8% of all 6,529 late orders, 4.5% rate), RJ 1,495 (22.9%, 12.2% rate), MG 519, BA 395, RS 325.

## Calculated columns (`fact_orders`)

`days_late` is the delivered date minus the estimated date, in days (blank for undelivered orders).

```
Delivery Timing = VAR d = fact_orders[days_late] RETURN SWITCH ( TRUE (), ISBLANK ( d ), BLANK (), d <= -15, "15+ days early", d <= -8, "8–14 days early", d <= -1, "1–7 days early", d = 0, "On the due date", d <= 3, "1–3 days late", d <= 7, "4–7 days late", d <= 14, "8–14 days late", "15+ days late" )
Delivery Timing Order = VAR d = fact_orders[days_late] RETURN SWITCH ( TRUE (), ISBLANK ( d ), BLANK (), d <= -15, 1, d <= -8, 2, d <= -1, 3, d = 0, 4, d <= 3, 5, d <= 7, 6, d <= 14, 7, 8 )
```

`Delivery Timing` is sorted by `Delivery Timing Order`.

```
Dispatch Days = IF ( fact_orders[is_valid_delivery] && NOT ISBLANK ( fact_orders[order_delivered_carrier_date] ), DATEDIFF ( fact_orders[order_purchase_timestamp], fact_orders[order_delivered_carrier_date], DAY ) )
Transit Days = IF ( fact_orders[is_valid_delivery] && NOT ISBLANK ( fact_orders[order_delivered_carrier_date] ), DATEDIFF ( fact_orders[order_delivered_carrier_date], fact_orders[order_delivered_customer_date], DAY ) )
Delivery Status = SWITCH ( TRUE (), fact_orders[is_valid_delivery] <> TRUE (), BLANK (), fact_orders[is_late] = TRUE (), "Late", "On time" )
```

`DATEDIFF` counts calendar-day boundaries, so for every order Dispatch Days + Transit Days = days from purchase to delivery
(3.19 + 9.29 = 12.49, the same as `Avg Delivery Days`). One delivered order has no carrier date, so it has no split.

On `fact_order_items`, for the seller scorecard:

```
Dispatch Days = LOOKUPVALUE ( fact_orders[Dispatch Days], fact_orders[order_id], fact_order_items[order_id] )
```

On `dim_seller`, the label the seller scorecard and scatter show instead of the 32-character ID:

```
Seller Code = LEFT ( dim_seller[seller_id], 8 )
```

The first 8 characters are unique across all 3,095 sellers (checked in `sql/05_check_sellers.sql`), so no two sellers merge.

## Overview page checks

Recomputed with `sql/04_check_overview.sql` (run: `uv run python src/check_totals.py sql/04_check_overview.sql`). All match the report's tooltips.

| Delivery timing | Delivered orders | Avg review | 1–2★ share |
|---|---|---|---|
| 15+ days early | 34,612 | 4.33 | 9.0% |
| 8–14 days early | 36,299 | 4.31 | 8.9% |
| 1–7 days early | 17,308 | 4.20 | 10.2% |
| On the due date | 1,290 | 4.03 | 12.4% |
| 1–3 days late | 1,868 | 3.29 | 32.2% |
| 4–7 days late | 1,801 | 2.10 | 67.7% |
| 8–14 days late | 1,478 | 1.67 | 80.2% |
| 15+ days late | 1,382 | 1.72 | 78.3% |

- Arriving earlier barely moves reviews (4.20 to 4.33 across the early buckets); arriving late drops them fast.
- Late rate by purchase month: about 3% for most of Jan–Aug 2017; 12.4% in Nov 2017 (904 of 7,288), when orders rose 63% on Oct (7,544 vs 4,631);
  14.1% in Feb 2018 and 19.0% in Mar 2018 (1,328 of 7,003), with orders flat (Mar 7,211 vs Jan 7,269); 1.2% in Jun 2018.
- Report theme: `powerbi/olist_delivery_theme.json` (palette and chart chrome from the data-viz reference palette; gray #8C8C8C and red #DC3C3D checked for contrast and colour-blind separation).

## Sellers page checks

Recomputed with `sql/05_check_sellers.sql` (run: `uv run python src/check_totals.py sql/05_check_sellers.sql`). All match the report.

| Delivery status | Orders | Dispatch days | Transit days | Total |
|---|---|---|---|---|
| On time | 89,509 | 2.99 | 7.94 | 10.92 |
| Late | 6,528 | 6.01 | 27.89 | 33.90 |
| All delivered | 96,037 | 3.19 | 9.29 | 12.49 |

- Late orders take 23.0 extra days: 20.0 in carrier transit, 3.0 in seller dispatch. This is the page headline.
- 423 of 3,068 sellers (any order in the period) have 50+ delivered orders. Top 5 by late orders above the 6.8% rate:
  `4a3ca931…` SP 1,770 delivered, 9.72% late, 51.67; `06a2c3af…` MA 385, 19.22%, 47.83; `4869f7a5…` SP 1,124, 10.50%, 41.59;
  `1f50f920…` SP 1,399, 8.86%, 28.89; `81602554…` SP 380, 13.68%, 26.17.
- Seller late rate vs `Seller Avg Review`, 423 sellers with 50+ orders: r = −0.515. Mean of seller averages by late-rate band:
  under 5% 4.23 (179 sellers), 5–10% 4.10 (163), 10–15% 3.93 (62), 15% and up 3.58 (19).
- Display formats on the scorecard: `Seller Late %` 1 decimal, `Excess Late Orders` whole numbers (4a3ca931 shows 52 for 51.67), `Seller Delivered Orders` with a thousands separator.
- The scatter keeps the scorecard's visual filter (`Seller Delivered Orders` ≥ 50, on the Delivered tooltip field).
- Clicking a seller in the scorecard filters the scatter but not the cards or the dispatch/transit chart: those read
  `fact_orders`, and `dim_seller` only filters `fact_order_items`.
- Handoff deadline (`shipping_limit_date`, DuckDB only, not in the model; latest limit per order):

| Rule | Orders handed over late | Late rate if handed over late | Late rate otherwise | Late orders with a late handoff |
|---|---|---|---|---|
| Calendar day (same-day handoff counts as on time) | 5.7% | 26.8% | 5.6% | 1,457 of 6,528 (22%) |
| Timestamp (exact deadline) | 8.9% | 21.1% | 5.4% | 1,811 of 6,528 (28%) |

  Either way, most late orders (72–78%) reached the carrier on time, which supports the carrier-transit headline.

## Recommendations page checks

Sized with `sql/06_check_recommendations.sql` (run: `uv run python src/check_totals.py sql/06_check_recommendations.sql`).
Benchmarks: 6.8% marketplace late rate; 1–2★ share 62.42% for late orders vs 9.25% for on-time orders (gap 53.17 points).
Avoidable late orders = late orders above the benchmark rate. Review impact = avoidable late orders × 53.17% (association, not cause). Levers overlap, so they are not added.

| Lever | Evidence | Avoidable late orders | Extra 1–2★ reviews |
|---|---|---|---|
| 1. Peak months (Nov 2017, Feb 2018, Mar 2018) | 3,158 of 6,529 late orders (48.4%); transit 11.1 / 13.4 / 13.0 days vs 8.0–8.8 in May–Oct 2017; promised days 23.2 / 25.2 / 22.7 | 1,741 | 926 |
| 2. Seller handoff deadline (calendar-day rule) | 5,443 late handoffs, 26.8% late vs 5.6% when on time; 1,457 of 6,528 late orders had a late handoff | 1,152 | 613 |
| 3. SP to RJ lane | 1,152 late of 8,156 (14.1%); transit 12.83 vs 4.76 days SP to SP; dispatch 3.35 vs 3.10; RJ promise 26.9 days vs 29-day p90 delivery | 598 | 318 |

- The transit-by-month line chart reads `Avg Transit Days` by `dim_date[Month]`; tooltips match DuckDB (Feb 2018 13.4, Mar 2018 13.0, Oct 2017 8.4, May 2017 8.3).
- Delivered share is 97–99% for every month from Mar to Aug 2018, so the low mid-2018 transit is not explained by undelivered orders being dropped.
- SP to RJ has the most late orders above the 6.8% rate of any route (598); next are SP to BA (140), SP to ES (81), SP to CE (67), SP to SC (64).
