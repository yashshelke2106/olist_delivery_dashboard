# Data provenance, profile and rules

## Source
Olist Brazilian e-commerce public dataset — https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce — licence CC BY-NC-SA 4.0 (non-commercial). Downloaded 2026-12-14.

## Raw tables (profiled 2026-12-14, sql/01_profile.sql)
| Table | Rows | Notes |
|---|---|---|
| orders | 99,441 | purchases 2016-09-04 to 2018-10-17 |
| order_items | 112,650 | one row per item; 98,666 orders have items; up to 21 items per order |
| order_payments | 103,886 | several payments per order possible |
| order_reviews | 99,224 | 547 orders have 2+ reviews; 789 review ids appear on 2+ orders |
| customers | 99,441 | 96,096 unique people (customer_unique_id) |
| sellers | 3,095 | |
| products | 32,951 | 610 with no category; 2 categories with no English name (pc_gamer, portateis_cozinha_e_preparadores_de_alimentos) |
| category translation | 71 | |
| geolocation | 1,000,163 | not used: repeats zip prefixes; state and city already on customers and sellers |

## Order status
| Status | Orders | With actual delivery date |
|---|---|---|
| delivered | 96,478 | 96,470 |
| shipped | 1,107 | 0 |
| canceled | 625 | 6 |
| unavailable | 609 | 0 |
| invoiced | 314 | 0 |
| processing | 301 | 0 |
| created | 5 | 0 |
| approved | 2 | 0 |

## Headline profile facts
- Late = delivered after the estimated delivery date, by calendar day. 6.77% of delivered orders are late.
- Delivered orders take 12.5 days on average and arrive 11.9 days before the estimate on average.
- 1,278 orders contain items from more than one seller.
- 166 orders have a carrier or delivery date earlier than the purchase time.
- 2016 (329 orders) and Sep–Oct 2018 (20 orders) are nearly empty months.

## Rules (decided from the profile)
| Rule | Applies to | Reason |
|---|---|---|
| Analysis window Jan 2017 – Aug 2018 | all pages | months outside it hold only 349 orders between them (329 in 2016, 20 in Sep–Oct 2018) |
| Delivery measures use delivered orders with an actual delivery date only | on-time %, days late, delivery days | other statuses have no delivery date |
| One review per order: the latest answered | review measures | 547 orders have several reviews |
| Price and freight summed at item level, never after joining to orders | GMV, freight | one order has up to 21 item rows |
| Seller lateness: an order's lateness is counted for every seller in it | seller scorecard | 1,278 multi-seller orders share one delivery date; state this limitation |
| Exclude 166 orders with dates before purchase from delivery measures | delivery measures | impossible timestamps |
| Missing / untranslated category → "unknown" / Portuguese name kept | category dimension | 610 products, 2 categories |
