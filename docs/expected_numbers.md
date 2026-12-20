# Expected numbers

The values a correct run produces. Compare them with the check section at the end of
`sql/egypt_food_prices.sql`. If any line differs, the difference is a real signal: it means
a cleaning rule, a join or a filter is not behaving as intended, so find it before building
the report.

The figures below were reproduced independently from the same source files before the
script was written, so they are not a copy of the script's own output.

## KPIs (`mart.Kpi`)

| Column | Expected | Note |
| --- | --- | --- |
| `BasketIndexLast` | 554.6 | October 2026, 2015 average = 100 |
| `BasketIndexLastMonth` | 202610 | |
| `CpiLast` | 617.8 | June 2026, latest month FAOSTAT has |
| `CpiLastMonth` | 202606 | |
| `PeakYoyPct` | 81.4 | February 2023 |
| `PeakYoyMonth` | 202302 | |
| `OfficialPeakPct` | 73.6 | September 2023 |
| `Fx2015Avg` | 7.69 | EGP per USD, 2015 average |
| `FxLast` | 50.25 | October 2026 |
| `UsdIndexLast` | 85.1 | basket priced in dollars, 2015 = 100 |

## Row counts after load

| Table | Expected rows |
| --- | --- |
| `stg.WfpPrices` | 3,720 |
| `stg.WfpMarkets` | 80 |
| `stg.FaostatFoodCpi` | 943 |
| `stg.FaostatFx` | 672 |

## Coverage (`mart.Coverage`)

| Measure | Expected |
| --- | --- |
| Months in `dim.Month` | 195 (August 2010 to October 2026) |
| Months with data | 193 |
| Missing months | March 2015 (201503), May 2016 (201605) |
| Items in `dim.Item` | 37 |
| Distinct raw labels in `dim.ItemAlias` | 40 |
| Cairo rows dropped as duplicates | 132 |
| Item-months kept from Cairo only | 980 |

## Flagged observations (expected: 9)

| Item | MonthKey | Price EGP |
| --- | --- | --- |
| Pasta | 201202 | 5.00 |
| Beans (fava, dry) | 201205 | 7.90 |
| Lentils | 201205 | 8.10 |
| Wheat flour | 201310 | 6.50 |
| Chicken | 201311 | 21.50 |
| Beans (fava, dry) | 201609 | 10.25 |
| Wheat flour | 202310 | 25.88 |
| Sugar | 202603 | 61.00 |
| Lentils | 202606 | 51.30 |

## Top movers since 2015 (`mart.ItemChange`)

Price 2015 is the item's 2015 average; price last is its last unflagged observation, which
is not the same month for every item.

| Item | 2015 avg | Last | Last month | Multiple |
| --- | --- | --- | --- | --- |
| Pasta | 3.97 | 28.90 | 202603 | 7.29 |
| Sugar | 5.51 | 39.30 | 202602 | 7.14 |
| Rice | 4.48 | 29.70 | 202610 | 6.64 |
| Wheat flour | 4.04 | 24.20 | 202610 | 5.98 |
| Beans (fava, dry) | 9.90 | 58.30 | 202610 | 5.89 |
| Lentils | 12.89 | 66.90 | 202610 | 5.19 |
| Tomatoes | 4.24 | 21.70 | 202610 | 5.12 |
| Eggs | 0.94 | 4.40 | 202610 | 4.67 |
| Fish (tilapia) | 22.67 | 95.60 | 202603 | 4.22 |
| Chicken | 21.35 | 87.50 | 202610 | 4.10 |

## Pass-through, January 2022 to December 2024 (`mart.PassThrough`)

FX change over the window: +222.5%.

| Item | Price change % | Pass-through |
| --- | --- | --- |
| Sugar | 251.0 | 1.13 |
| Eggs | 217.6 | 0.98 |
| Fish (tilapia) | 204.5 | 0.92 |
| Rice | 198.3 | 0.89 |
| Pasta | 191.2 | 0.86 |
| Lentils | 180.3 | 0.81 |
| Chicken | 175.1 | 0.79 |
| Cheese (local, processed, Nesto) | 167.5 | 0.75 |
| Wheat flour | 150.4 | 0.68 |
| Milk (fresh) | 151.8 | 0.68 |
| Oil (cotton) | 144.2 | 0.65 |
| Cucumbers (medium sized) | 133.9 | 0.60 |
| Beans (fava, dry) | 105.2 | 0.47 |
| Tomatoes | 101.8 | 0.46 |

## Year-on-year checkpoints (`mart.Inflation`)

| Point | Expected |
| --- | --- |
| 2022 calendar year change, basket | +68.8% |
| 2023 calendar year change, basket | +49.7% |
| Peak month | February 2023, +81.4% |
| Basket in USD, peak | 141.4 in February 2024 |
| Basket in USD, latest | 85.1 in October 2026 |

## Seasonality sample (`mart.Seasonality`, median deviation from own 12-month average)

| Item | Cheapest month | Dearest month | Swing |
| --- | --- | --- | --- |
| Tomatoes | February, 21.7% below its average | October, 29.0% above | 50.7 points |
| Onions (red) | August, 13.7% below | April, 11.2% above | 24.9 points |
| Potatoes | June, 16.8% below | November, 21.1% above | 37.9 points |
| Cucumbers (medium sized) | November, 14.7% below | September, 10.3% above | 25.0 points |

These are medians over 16 years, so a single year's chart will not match them exactly. The
tomatoes line is the one that matters for the argument: a 25% swing in a normal year is
season, not inflation.
