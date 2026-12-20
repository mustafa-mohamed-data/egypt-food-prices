# Power BI build guide

The report reads the SQL Server marts. Every number on every page comes from a view or a
measure, so a refresh after a data update changes the report and nothing has to be redone
by hand.

There is no `.pbix` in this repository on purpose: a report file carries a machine-specific
data source and a cached model, so a file built elsewhere opens with broken credentials and
stale data. This guide builds it from the marts in about an hour, and the result is a report
that refreshes on your machine.

A `.pbit` template would need Power BI Desktop to author and test. It is not produced here,
and a hand-written template that has never been opened by Desktop is not something to ship.

## 0. Before you start

1. Run `sql/egypt_food_prices.sql` on SQL Server and confirm the check section matches
   `docs/expected_numbers.md`. Do not build a report on an unverified model.
2. Install Power BI Desktop, latest version.
3. Know your server name: `localhost\SQLEXPRESS` for a default Express install, or the
   instance name you chose. The database is `EgyptFoodPrices`.

## 1. Connect

1. Power BI Desktop, **Get data**, **SQL Server**.
2. Server: your instance. Database: `EgyptFoodPrices`. Data connectivity mode: **Import**.
   Import is right here: the data is under 4,000 rows and does not change hourly.
3. In the Navigator, tick these six and nothing else:

   | Table | Why |
   | --- | --- |
   | `dim.Month` | the calendar spine, one row per month |
   | `dim.Item` | item names, unit, `IsPerishable`, `InBasket` |
   | `fact.PriceMonthly` | the cleaned monthly price, one row per item per month |
   | `fact.FxMonthly` | EGP per USD |
   | `fact.FoodCpi` | the official food CPI |
   | `mart.Inflation` | index, USD index, YoY, official series side by side |

   Load `mart.ItemChange`, `mart.PassThrough` and `mart.Seasonality` only if you want the
   precomputed tables for pages 4 to 6. The guide builds those pages from measures on
   `fact.PriceMonthly` instead, which keeps the model smaller and the numbers live. Pick one
   approach and stay with it.

4. **Transform data** and check the types before loading:
   - `dim.Month[MonthStart]` = Date, `MonthKey` = Whole number, `Year` = Whole number
   - `fact.PriceMonthly[PriceEgp]` = Fixed decimal number (currency)
   - `fact.FxMonthly[EgpUsd]` = Decimal number
   - `fact.FoodCpi[CpiIndex]`, `[FoodInflationPct]` = Decimal number
   - `mart.Inflation[BasketIndex]`, `[BasketIndexUsd]`, `[BasketYoyPct]` = Decimal number
5. **Close and apply**.

## 2. Model

1. In Model view, confirm these relationships. Power BI usually detects them; fix them if
   not.

   | From | To | Cardinality | Direction |
   | --- | --- | --- | --- |
   | `dim.Month[MonthKey]` | `fact.PriceMonthly[MonthKey]` | 1 to many | single |
   | `dim.Item[ItemKey]` | `fact.PriceMonthly[ItemKey]` | 1 to many | single |
   | `dim.Month[MonthKey]` | `fact.FxMonthly[MonthKey]` | 1 to many | single |
   | `dim.Month[MonthKey]` | `fact.FoodCpi[MonthKey]` | 1 to many | single |
   | `dim.Month[MonthKey]` | `mart.Inflation[MonthKey]` | 1 to many | single |

2. `dim.Month` is the only date table. Mark it as a date table on `MonthStart`
   (Table tools, **Mark as date table**). Do not create a second calendar.
3. Hide the key columns from report view: `MonthKey` and `ItemKey` everywhere.
4. Sort `dim.Month[MonthName]` by `dim.Month[Month]`, otherwise the month axis sorts
   alphabetically.
5. In `dim.Item`, set `ItemName` as the sort column for any label column you add.

## 3. Measures

Create a dedicated measure table: **Home**, **Enter data**, name it `_Measures`, and put
every measure there. One place to find them all.

```dax
Basket Index =
CALCULATE (
    MAX ( 'mart.Inflation'[BasketIndex] ),
    LASTNONBLANK ( 'dim.Month'[MonthStart], 1 )
)

Basket Index USD =
CALCULATE (
    MAX ( 'mart.Inflation'[BasketIndexUsd] ),
    LASTNONBLANK ( 'dim.Month'[MonthStart], 1 )
)

Multiple Since 2015 = DIVIDE ( [Basket Index], 100 )

Official Food CPI =
CALCULATE (
    MAX ( 'fact.FoodCpi'[CpiIndex] ),
    LASTNONBLANK ( 'dim.Month'[MonthStart], 1 )
)

Official Multiple Since 2015 = DIVIDE ( [Official Food CPI], 100 )

Basket YoY % =
CALCULATE (
    MAX ( 'mart.Inflation'[BasketYoyPct] ),
    LASTNONBLANK ( 'dim.Month'[MonthStart], 1 )
)

Peak YoY % = MAX ( 'mart.Inflation'[BasketYoyPct] )

Peak YoY Month =
CALCULATE (
    SELECTEDVALUE ( 'dim.Month'[MonthStart] ),
    TOPN ( 1, ALL ( 'dim.Month'[MonthStart] ), [Peak YoY %], DESC )
)

EGP per USD =
CALCULATE (
    AVERAGE ( 'fact.FxMonthly'[EgpUsd] ),
    LASTNONBLANK ( 'dim.Month'[MonthStart], 1 )
)

EGP per USD 2015 =
CALCULATE ( AVERAGE ( 'fact.FxMonthly'[EgpUsd] ), 'dim.Month'[Year] = 2015 )

FX Multiple = DIVIDE ( [EGP per USD], [EGP per USD 2015] )

Item Price 2015 =
CALCULATE (
    AVERAGE ( 'fact.PriceMonthly'[PriceEgp] ),
    'dim.Month'[Year] = 2015,
    'fact.PriceMonthly'[IsFlagged] = FALSE
)

Item Price Last =
CALCULATE (
    AVERAGE ( 'fact.PriceMonthly'[PriceEgp] ),
    LASTNONBLANK ( 'dim.Month'[MonthStart], 1 ),
    'fact.PriceMonthly'[IsFlagged] = FALSE
)

Item Multiple = DIVIDE ( [Item Price Last], [Item Price 2015] )

Items With Data = COUNTROWS ( 'dim.Item' )
```

Two rules while writing DAX here. Always filter `IsFlagged = FALSE` when you touch a price,
so the nine flagged observations stay out of every visual. And always use `LASTNONBLANK`,
because items end in different months and a plain `MAX` over a filtered table silently
picks the wrong row.

## 4. Page 1, the headline

1. Page name: **The number**.
2. Five card visuals across the top, each with a measure: `Multiple Since 2015`,
   `Official Multiple Since 2015`, `Peak YoY %`, `FX Multiple`, `Basket Index USD`.
3. Card formatting: value 28pt semibold, label 10pt uppercase grey. No borders, no shadow.
4. Under the cards, a text box with the one-sentence conclusion: the basket is 5.5 times its
   2015 level, the official food index is 6.2 times, and in dollars the basket is below where
   it started.
5. A small table of sources with the pull date, so the report carries its own provenance.

## 5. Page 2, the timeline

1. Page name: **Timeline**.
2. Line chart. Axis `dim.Month[MonthStart]`. Values `Basket Index` and `Official Food CPI`
   rebased: add a measure `Official Index Rebased = DIVIDE ( [Official Food CPI], 100 ) * 100`
   only if you want both on one axis. Simpler and more honest: put the basket on the line
   chart and the official index on a second line chart directly beneath, sharing the axis.
3. Add a column chart of `Basket YoY %` by `dim.Month[MonthStart]` below the line. Colour
   columns above 50% in the accent colour `#C2410C`, the rest in grey `#9AA6AF`.
4. Add vertical reference lines for the devaluations: March 2016, November 2016, March 2022,
   October 2022, March 2023, March 2024. Use a constant line on the date axis, or a thin
   rectangle shape over the plot area. Label them once, at the top.
5. Add a date slicer (Between) on `dim.Month[MonthStart]` in the page header.

## 6. Page 3, one item at a time

1. Page name: **Items**.
2. Line chart. Axis `dim.Month[MonthStart]`. Values `Item Price Last` is wrong here: use
   `AVERAGE ( 'fact.PriceMonthly'[PriceEgp] )` as a measure called `Price EGP`, with the
   `IsFlagged = FALSE` filter applied in the measure.
3. Add a slicer on `dim.Item[ItemName]`, style **Dropdown**, single select.
4. Add a card showing `Item Multiple` for the selected item.
5. Set the y-axis to start at zero and to **not** include zero only if the shape is
   unreadable otherwise. State which you chose in the page subtitle.

## 7. Page 4, what moved

1. Page name: **What moved**.
2. Clustered bar chart. Axis `dim.Item[ItemName]`. Value `Item Multiple`. Sort descending by
   `Item Multiple`. Show data labels, one decimal, suffix `x`.
3. Filter the visual to the nine basket items first, then add a bookmark that switches the
   same visual to all 37 items. Name the bookmarks **Staples** and **Everything**.
4. Conditional colour: above 5.0x accent `#C2410C`, 3.0x to 5.0x amber `#C98A16`, below
   3.0x grey.
5. Add a text box naming the pattern: the top of the list is the imported or administratively
   priced items.

## 8. Page 5, pass-through and season

1. Page name: **Pass-through**.
2. Scatter chart. X `FX change %` is constant across items, so use a bar chart instead:
   axis `dim.Item[ItemName]`, value a measure `Pass Through` computed from
   `mart.PassThrough[PassThrough]`, sorted descending. Add a constant line at 1.0 and label
   it **full pass-through**.
3. Line chart for seasonality. Axis `dim.Month[Month]` (the number, sorted), value the median
   deviation from `mart.Seasonality`, legend `ItemName`. Filter to the four fresh items.
4. A text box with the method note: index construction, unit normalisation, the outlier rule,
   the two missing months, and the fact that the basket weights are equal rather than from a
   survey. The report should carry its own limits.

## 9. Formatting pass

1. Theme: white background, ink `#12181F`, secondary text `#5F6B76`, accent `#C2410C`,
   secondary accent `#0F766E`. Save it as a theme JSON and apply it to all pages at once.
2. Font: Segoe UI throughout. Numbers right-aligned, labels left-aligned.
3. One slicer panel on the left of every page, same position, same width. No page scrolls.
4. Turn off gridlines and axis titles where the label already says what the axis is.
5. Check every page at 1280 wide, which is what a laptop screen shows.

## 10. Check before you share

1. On page 1, the five cards read 5.5x, 6.2x, 81.4%, 6.5x and 85. If any card differs, a
   filter or a relationship is wrong.
2. On page 4, the top three are pasta 7.3x, sugar 7.1x, rice 6.6x.
3. On page 5, sugar 1.13 and tomatoes 0.46 sit at opposite ends of the pass-through chart.
4. Open the model, check the relationship list has no inactive or many-to-many relationship
   you did not create.
5. Save as `egypt-food-prices.pbix`. Do not commit it to the repository: it holds your server
   name. Publish to the Power BI service instead if you want a shareable link, and put that
   link in the README.
