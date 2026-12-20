# Egypt food prices, 2010 to 2026

A SQL Server and Power BI project on 16 years of Egyptian food prices: how far prices
moved, when each jump happened, which items drove it, and how much of the devaluation
reached the shelf.

The work runs end to end in SQL Server. The raw files land in staging tables untouched,
the cleaning and the analysis live in T-SQL, and the marts at the end are what Power BI
reads. Nothing is calculated in a spreadsheet and nothing is typed by hand.

Data: World Food Programme Egypt food prices and market list, plus FAOSTAT food CPI and
the EGP/USD rate. All four files are public, monthly, and cover the same window.

## The question

Three questions, in this order:

1. How far did the price of a basic food basket move between 2010 and 2026, and how does
   that compare with the official food CPI?
2. When did the jumps happen, and which items drove each one?
3. Did the currency devaluation pass straight through to the shelf, or did some items
   absorb it?

## Headline numbers

| Measure | Value |
| --- | --- |
| Basket index, October 2026 (2015 average = 100) | **554.6** |
| Basket multiple since 2015 | **5.5x** |
| Official food CPI, June 2026 (2015 = 100) | 617.8, about **6.2x** |
| Peak year-on-year change, basket | **+81.4%**, February 2023 |
| Official peak year-on-year, food CPI | +73.6%, September 2023 |
| EGP per USD, 2015 average to October 2026 | 7.69 to 50.25, **6.5x** |
| Same basket priced in USD (2015 = 100) | **85** |
| Items tracked | 37 |
| Monthly price observations | 3,720 |
| Months in the series | 193, August 2010 to October 2026 |

The basket in dollars ends below 100. In dollar terms, Egyptian staple food is cheaper in
2026 than it was in 2015. The entire rise is a currency story, not a world market story.

## Data

| File | Rows | What it is | Source | Licence |
| --- | --- | --- | --- | --- |
| `wfp_food_prices_egy.csv` | 3,720 | Monthly retail prices, 40 commodity labels, 6 units, 2 market labels | [WFP Egypt Food Prices on HDX](https://data.humdata.org/dataset/230e991f-3438-4763-8044-e424b5a67bec) | CC BY-IGO |
| `wfp_markets_egy.csv` | 80 | Market list and coordinates | same HDX dataset | CC BY-IGO |
| `faostat_food_cpi_egy.csv` | 943 | Egypt food consumer price index, monthly, 2015 = 100 | [FAOSTAT on HDX](https://data.humdata.org/dataset/cf5df9f6-ec62-43c0-942c-03b4b4b1e28b) | CC BY-IGO |
| `faostat_egp_usd_egy.csv` | 672 | EGP per USD, monthly average | same HDX dataset | CC BY-IGO |

All four files were pulled on 20 December 2026 and are committed as downloaded, with the
original line endings and encoding, so the load can be repeated exactly.

## How it is built

The script is `sql/egypt_food_prices.sql`. It runs top to bottom in one go and it is
idempotent: every table and view is dropped and rebuilt, so a second run gives the same
result. It follows the usual four layers.

1. **Database and schemas.** `EgyptFoodPrices` with `stg`, `dim`, `fact`, `mart`.
2. **Staging.** Four tables whose columns match the CSV headers exactly, every column
   `nvarchar`. Nothing is cast at load time, so a bad value shows up later instead of
   disappearing. `BULK INSERT` with `FORMAT='CSV'`, UTF-8 codepage, `FIELDQUOTE` for the
   quoted FAOSTAT fields.
3. **Dimensions.** `dim.Month` is a calendar spine built by a recursive CTE: every month
   from August 2010 to October 2026, so months with no data still exist and gaps stay
   visible in the charts. `dim.ItemAlias` maps the 40 raw labels to canonical item names,
   one row per raw label with the evidence for the merge. `dim.Item` carries `UnitNorm`,
   `IsPerishable` and `InBasket`.
4. **Facts.** `fact.PriceStage` is the typed, unit-normalised staging copy.
   `fact.PriceMonthly` is one row per item per month after the market dedupe, with a
   primary key on `(MonthKey, ItemKey)` and foreign keys to the dimensions.
   `fact.FxMonthly` and `fact.FoodCpi` carry the two FAOSTAT series, one row per month.
5. **Marts.** Seven views: `mart.BasketIndex`, `mart.Inflation`, `mart.ItemChange`,
   `mart.PassThrough`, `mart.Seasonality`, `mart.Coverage`, `mart.Kpi`.
6. **Checks.** The last section prints the KPI row and the top movers, pass-through and
   flagged rows, each next to the value it should match. See `docs/expected_numbers.md`.

The outlier test uses `LAG` and `LEAD` over the item series, the market dedupe uses
`ROW_NUMBER()`, the index uses `EXP(SUM(LOG(...)))` to chain monthly geometric means, and
the year-on-year series uses `LAG(..., 12)`.

## Cleaning decisions

Each decision is in the script next to the code that makes it.

1. **Two market labels, one series.** The file carries `National Average` and
   `Cairo (national average)`. Where both exist for the same item and month the values are
   identical, so the Cairo row is a duplicate, not a second observation. 132 such rows are
   dropped. National wins, and Cairo is kept only where national has nothing, which is 980
   item-months.
2. **Units normalised to the kilogram.** Oils published per 800 g are multiplied by 1.25.
   Anything sold per 8 pieces is divided by 8 and kept as a piece price. Everything else is
   already per kg or per litre.
3. **Renamed labels merged.** Four labels that look like different products report
   identical prices for 22 overlapping months, which is not something two different
   products do. They are merged, and `dim.ItemAlias` records the raw label, the canonical
   name and the evidence.
4. **Outliers flagged, not deleted.** Two narrow rules. A month more than 20% away from the
   average of its two neighbours that is fully reversed the next month, which is what a
   pack-size change or a typo looks like. And an unconfirmed jump above 40% in the final
   month of a series. Fresh produce is exempt, because tomatoes really do swing that far.
   Nine observations are flagged across the whole 16 years, and they are left out of the
   index and shown on the dashboard rather than dropped.
5. **No imputation.** Two months have no collection at all, March 2015 and May 2016. They
   stay empty and nothing is filled in. The ratio is taken over the full month grid, so the
   missing month and the month after it have no ratio at all: the index carries the previous
   value forward across them and the movement in those two months counts as zero. The series
   does not break and no price is invented, but those two months are a known, stated loss.
6. **The CPI series is not adjusted.** FAOSTAT reports the food CPI at 2015 = 100. It is
   compared as published, with no rebasing.

## Definitions

**The basket.** Rice, sugar, lentils, pasta, dry fava beans, wheat flour, eggs, chicken,
tomatoes. Nine staples, equal weights. There is no household expenditure survey behind the
weights, and that is a real limitation, not a detail.

**The index.** A chained monthly geometric mean of matched price ratios, rebased so the
2015 average is 100. Geometric rather than arithmetic so that a 10% rise and a 10% fall
cancel out. Chained rather than a fixed basket so that an item missing in one month does not
break the series.

**Pass-through.** An item's price change from January 2022 to December 2024 divided by the
EGP/USD change over the same window. A value of 1.0 means the item moved exactly with the
currency. Below 1.0 means something absorbed part of it.

**Seasonality.** For each month, the median deviation of the item's price from its own
centred 12-month average. It separates a normal harvest cycle from inflation.

## What the data says

1. **The basket is 5.5x its 2015 level; the official food CPI is about 6.2x.** Two
   independent series, built from different collections, land in the same place. That is
   the strongest check in the project.
2. **There were two waves.** From 2011 to 2021 the basket tracked the currency and world
   food prices with a slow drift. Then it broke: +68.8% through 2022, +49.7% through 2023,
   peaking at +81.4% year-on-year in February 2023.
3. **The items that moved most are the imported or administratively priced ones.** Pasta
   7.29x, sugar 7.14x, rice 6.64x, wheat flour 5.98x, dry beans 5.89x. Eggs 4.67x and
   chicken 4.10x, which are domestic, moved least among the staples.
4. **Pass-through was close to complete for the import bill and partial for local
   produce.** Sugar 1.13, eggs 0.98, tilapia 0.92, rice 0.89, pasta 0.86, lentils 0.81,
   chicken 0.79, wheat flour 0.68, milk 0.68, cotton seed oil 0.65, cucumbers 0.60, dry
   beans 0.47, tomatoes 0.46. The currency moved 222.5% over the window.
5. **Fresh produce moves 25% a year on season, and that is not inflation.** Tomatoes swing
   roughly a quarter above and below their own annual average depending on the month.
   Reading a monthly vegetable price as an inflation signal is how people get this wrong.
6. **In dollars, food got cheaper.** The same basket, divided by the monthly exchange rate
   and rebased to 2015, ends at 85. Its dollar peak was 141 in February 2024.

## What this does not show

- The basket weights are equal, not from a household survey. A real consumption basket
  leans on bread and oils far more than on lentils, and would show a different number.
- The prices are retail prices from WFP collection points, mostly Cairo and the national
  average. Rural Upper Egypt is not the same market.
- The series is monthly averages. It cannot date a single day's price change, so the
  relationship between a devaluation in a given week and a shelf price is a monthly
  association, not a causal estimate.
- Two months are missing and nothing is imputed.
- The CPI comparison is between a nine-item index and an official all-food index. They
  agree closely, but they are not the same construct.

## Reproduce

1. Install SQL Server 2019 or later (Developer or Express) and SQL Server Management Studio.
2. Create a folder such as `C:\EgyptFoodPrices\data\` and put the four CSV files in it.
3. Open `sql/egypt_food_prices.sql` in SSMS and edit the one marked line in section 3,
   `@DataPath`, to point at that folder.
4. Run the whole script. It creates the database, loads the files, builds everything, and
   prints the check section at the end.
5. Compare the printed numbers with `docs/expected_numbers.md`. They should match row for
   row.
6. For the report layer, follow `docs/powerbi_build_guide.md`.

If `BULK INSERT` is refused, the SQL Server service account does not have read access to
the folder. Either grant it, or use SSMS "Import Flat File" into the four `stg` tables in
the same column order and continue from section 4.

## Repository layout

```
egypt-food-prices/
  index.html                       the interactive dashboard, served by GitHub Pages
  sql/egypt_food_prices.sql        the whole build, staging to marts
  data/raw/                        the four source files, as downloaded
  docs/expected_numbers.md         the values a correct run produces
  docs/powerbi_build_guide.md      report build, page by page
  README.md
  LICENSE
```

The interactive dashboard is a single self-contained HTML file with six tabs, and it needs
no server and no libraries. It is live at
**https://mustafa-mohamed-data.github.io/egypt-food-prices/**, and the same file opens
locally. The Power BI report reads the marts directly.

## Attribution

Data from the World Food Programme and FAOSTAT, both published through the Humanitarian
Data Exchange under CC BY-IGO. The analysis code is MIT licensed.

Built by Mustafa Mohamed, Cairo.
