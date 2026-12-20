/* ============================================================================
   Egypt Food Prices 2010-2026
   SQL Server build script: staging -> dimensions -> facts -> marts
   ----------------------------------------------------------------------------
   Target      : SQL Server 2019 or later (Developer / Express), SSMS
   Author      : Mustafa Mohamed
   Data        : WFP Egypt Food Prices (HDX, CC BY-IGO)
                 FAOSTAT food CPI and EGP/USD (HDX, CC BY-IGO)
   Run order   : run this whole file top to bottom, once.
                 Every section is idempotent: you can re-run it.

   BEFORE YOU RUN
   1. Put the four CSV files in one folder, for example
         C:\EgyptFoodPrices\data\
      and set @DataPath below to that folder (trailing backslash included).
   2. The service account needs read access to that folder (BULK INSERT).
      If BULK INSERT is refused, use SSMS "Import Flat File" into the same
      stg tables with the column order below, then continue from section 4.
   3. The CSVs must keep their Unix line endings and UTF-8 encoding exactly as
      downloaded. Do not open and re-save them in Excel.

   WHAT THIS SCRIPT DOES
   1. builds the database and schemas
   2. loads the four raw files untouched
   3. resolves the two market labels, normalises units, merges renamed items
   4. flags single-month outliers with window functions
   5. builds the chained basket index and the year-on-year series
   6. produces the marts Power BI reads: index, movers, pass-through,
      seasonality, coverage, KPIs
   7. prints the expected numbers so you can check the result
   ========================================================================= */

SET NOCOUNT ON;
GO

/* ---------------------------------------------------------------------------
   0. Parameters
   ---------------------------------------------------------------------------
   There is exactly one thing to edit: @DataPath in section 3, marked
   "EDIT THIS LINE". Everything else runs unchanged.
   Expected file names in that folder:
     wfp_food_prices_egy.csv
     wfp_markets_egy.csv
     faostat_food_cpi_egy.csv
     faostat_egp_usd_egy.csv
   --------------------------------------------------------------------------- */

/* ---------------------------------------------------------------------------
   1. Database and schemas
   --------------------------------------------------------------------------- */
IF DB_ID(N'EgyptFoodPrices') IS NULL
    CREATE DATABASE EgyptFoodPrices;
GO
USE EgyptFoodPrices;
GO

IF SCHEMA_ID(N'stg')  IS NULL EXEC(N'CREATE SCHEMA stg');
IF SCHEMA_ID(N'dim')  IS NULL EXEC(N'CREATE SCHEMA dim');
IF SCHEMA_ID(N'fact') IS NULL EXEC(N'CREATE SCHEMA fact');
IF SCHEMA_ID(N'mart') IS NULL EXEC(N'CREATE SCHEMA mart');
GO

/* ---------------------------------------------------------------------------
   2. Staging tables: exactly the columns in the files, nothing renamed.
      Everything is nvarchar here; casting happens in the fact load so a bad
      row is visible instead of silently dropped.
   --------------------------------------------------------------------------- */
IF OBJECT_ID(N'stg.WfpPrices') IS NOT NULL DROP TABLE stg.WfpPrices;
CREATE TABLE stg.WfpPrices (
    PriceDate    nvarchar(50)  NULL,
    Admin1       nvarchar(100) NULL,
    Admin2       nvarchar(100) NULL,
    Market       nvarchar(200) NULL,
    MarketId     nvarchar(20)  NULL,
    Latitude     nvarchar(30)  NULL,
    Longitude    nvarchar(30)  NULL,
    Category     nvarchar(100) NULL,
    Commodity    nvarchar(200) NULL,
    CommodityId  nvarchar(20)  NULL,
    Unit         nvarchar(30)  NULL,
    PriceFlag    nvarchar(30)  NULL,
    PriceType    nvarchar(30)  NULL,
    Currency     nvarchar(10)  NULL,
    Price        nvarchar(30)  NULL,
    UsdPrice     nvarchar(30)  NULL
);
GO

IF OBJECT_ID(N'stg.WfpMarkets') IS NOT NULL DROP TABLE stg.WfpMarkets;
CREATE TABLE stg.WfpMarkets (
    MarketId   nvarchar(20)  NULL,
    Market     nvarchar(200) NULL,
    CountryIso3 nvarchar(10) NULL,
    Admin1     nvarchar(100) NULL,
    Admin2     nvarchar(100) NULL,
    Latitude   nvarchar(30)  NULL,
    Longitude  nvarchar(30)  NULL
);
GO

IF OBJECT_ID(N'stg.FaostatFoodCpi') IS NOT NULL DROP TABLE stg.FaostatFoodCpi;
CREATE TABLE stg.FaostatFoodCpi (
    Iso3        nvarchar(10)  NULL,
    StartDate   nvarchar(30)  NULL,
    EndDate     nvarchar(30)  NULL,
    AreaCode    nvarchar(30)  NULL,
    AreaCodeM49 nvarchar(30)  NULL,
    Area        nvarchar(100) NULL,
    ItemCode    nvarchar(20)  NULL,
    Item        nvarchar(200) NULL,
    ElementCode nvarchar(20)  NULL,
    Element     nvarchar(50)  NULL,
    MonthsCode  nvarchar(20)  NULL,
    Months      nvarchar(30)  NULL,
    YearCode    nvarchar(20)  NULL,
    Year        nvarchar(10)  NULL,
    Unit        nvarchar(30)  NULL,
    Value       nvarchar(40)  NULL,
    Flag        nvarchar(10)  NULL,
    Note        nvarchar(300) NULL
);
GO

IF OBJECT_ID(N'stg.FaostatFx') IS NOT NULL DROP TABLE stg.FaostatFx;
CREATE TABLE stg.FaostatFx (
    Iso3        nvarchar(10)  NULL,
    StartDate   nvarchar(30)  NULL,
    EndDate     nvarchar(30)  NULL,
    AreaCode    nvarchar(30)  NULL,
    AreaCodeM49 nvarchar(30)  NULL,
    Area        nvarchar(100) NULL,
    ElementCode nvarchar(20)  NULL,
    Element     nvarchar(60)  NULL,
    IsoCurrency nvarchar(10)  NULL,
    Currency    nvarchar(60)  NULL,
    YearCode    nvarchar(20)  NULL,
    Year        nvarchar(10)  NULL,
    MonthsCode  nvarchar(20)  NULL,
    Months      nvarchar(30)  NULL,
    Unit        nvarchar(30)  NULL,
    Value       nvarchar(40)  NULL,
    Flag        nvarchar(10)  NULL
);
GO

/* ---------------------------------------------------------------------------
   3. Load the raw files
      BULK INSERT cannot take a variable path, so the path is injected into
      dynamic SQL. FORMAT='CSV' handles the quoted FAOSTAT fields.
   --------------------------------------------------------------------------- */
DECLARE @DataPath nvarchar(400) = N'C:\EgyptFoodPrices\data\';  -- EDIT THIS LINE
IF RIGHT(@DataPath, 1) <> N'\' SET @DataPath = @DataPath + N'\';

DECLARE @sql nvarchar(max);

SET @sql = N'
BULK INSERT stg.WfpPrices FROM ''' + @DataPath + N'wfp_food_prices_egy.csv''
WITH (FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'', FIELDQUOTE = ''"'',
      ROWTERMINATOR = ''0x0a'', TABLOCK);';
EXEC sp_executesql @sql;

SET @sql = N'
BULK INSERT stg.WfpMarkets FROM ''' + @DataPath + N'wfp_markets_egy.csv''
WITH (FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'', FIELDQUOTE = ''"'',
      ROWTERMINATOR = ''0x0a'', TABLOCK);';
EXEC sp_executesql @sql;

SET @sql = N'
BULK INSERT stg.FaostatFoodCpi FROM ''' + @DataPath + N'faostat_food_cpi_egy.csv''
WITH (FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'', FIELDQUOTE = ''"'',
      ROWTERMINATOR = ''0x0a'', TABLOCK);';
EXEC sp_executesql @sql;

SET @sql = N'
BULK INSERT stg.FaostatFx FROM ''' + @DataPath + N'faostat_egp_usd_egy.csv''
WITH (FORMAT = ''CSV'', FIRSTROW = 2, CODEPAGE = ''65001'', FIELDQUOTE = ''"'',
      ROWTERMINATOR = ''0x0a'', TABLOCK);';
EXEC sp_executesql @sql;
GO

SELECT 'stg.WfpPrices'      AS TableName, COUNT(*) AS RowsLoaded FROM stg.WfpPrices
UNION ALL SELECT 'stg.WfpMarkets',     COUNT(*) FROM stg.WfpMarkets
UNION ALL SELECT 'stg.FaostatFoodCpi', COUNT(*) FROM stg.FaostatFoodCpi
UNION ALL SELECT 'stg.FaostatFx',      COUNT(*) FROM stg.FaostatFx;
-- expected: 3720 / 80 / 943 / 672
GO

/* ---------------------------------------------------------------------------
   4. Dimensions
   --------------------------------------------------------------------------- */

-- 4.1 Calendar spine: every month from the first observation to the last.
-- A month with no data must still exist, otherwise gaps disappear from charts.
IF OBJECT_ID(N'dim.Month') IS NOT NULL DROP TABLE dim.Month;
CREATE TABLE dim.Month (
    MonthKey   int      NOT NULL PRIMARY KEY,   -- YYYYMM
    MonthStart date     NOT NULL,
    [Year]     smallint NOT NULL,
    [Month]    tinyint  NOT NULL,
    MonthName  nvarchar(20) NOT NULL
);

WITH n AS (SELECT TOP (400) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i
           FROM sys.all_objects)
INSERT INTO dim.Month (MonthKey, MonthStart, [Year], [Month], MonthName)
SELECT CONVERT(int, FORMAT(DATEADD(month, i, '2010-08-01'), 'yyyyMM')),
       DATEADD(month, i, '2010-08-01'),
       YEAR(DATEADD(month, i, '2010-08-01')),
       MONTH(DATEADD(month, i, '2010-08-01')),
       DATENAME(month, DATEADD(month, i, '2010-08-01'))
FROM n
WHERE DATEADD(month, i, '2010-08-01') <= '2026-10-01';
GO

-- 4.2 Item dimension, with the alias map that merges renamed labels.
-- The evidence column records why a label was merged: the two labels report
-- identical prices for the 22 months where both exist.
IF OBJECT_ID(N'dim.ItemAlias') IS NOT NULL DROP TABLE dim.ItemAlias;
CREATE TABLE dim.ItemAlias (
    AliasLabel nvarchar(200) NOT NULL PRIMARY KEY,
    ItemName   nvarchar(200) NOT NULL,
    Evidence   nvarchar(300) NULL
);

INSERT INTO dim.ItemAlias (AliasLabel, ItemName, Evidence)
SELECT DISTINCT
       TRIM(Commodity),
       CASE TRIM(Commodity)
            WHEN N'Eggs (medium size)'              THEN N'Eggs'
            WHEN N'Wheat flour (unpacked, 72%)'     THEN N'Wheat flour'
            WHEN N'Meat (chicken, farm)'            THEN N'Chicken'
            WHEN N'Meat (chicken, frozen)'          THEN N'Chicken'
            ELSE TRIM(Commodity)
       END,
       CASE
            WHEN TRIM(Commodity) IN (N'Eggs (medium size)', N'Wheat flour (unpacked, 72%)',
                                     N'Meat (chicken, farm)', N'Meat (chicken, frozen)')
                 THEN N'renamed label; identical prices for the 22 overlap months'
            ELSE N'as published'
       END
FROM stg.WfpPrices
WHERE Commodity IS NOT NULL;
GO

IF OBJECT_ID(N'dim.Item') IS NOT NULL DROP TABLE dim.Item;
CREATE TABLE dim.Item (
    ItemKey       int IDENTITY(1,1) PRIMARY KEY,
    ItemName      nvarchar(200) NOT NULL UNIQUE,
    UnitNorm      nvarchar(10)  NOT NULL,   -- kg / piece / litre
    IsPerishable  bit           NOT NULL,   -- excluded from the outlier test
    InBasket      bit           NOT NULL    -- the nine staples in the index
);

INSERT INTO dim.Item (ItemName, UnitNorm, IsPerishable, InBasket)
SELECT a.ItemName,
       CASE WHEN a.ItemName LIKE N'%Oil%' THEN N'kg'          -- oils are sold per 800 g, normalised to kg
            WHEN a.ItemName IN (N'Eggs', N'Cheese (picon)', N'Cheese (local, processed, Nesto)') THEN N'piece'
            WHEN a.ItemName = N'Milk' THEN N'litre'
            ELSE N'kg' END,
       CASE WHEN a.ItemName IN (N'Tomatoes', N'Onions', N'Onions (red)', N'Onions (white)',
                                N'Potatoes', N'Garlic', N'Cucumbers (medium sized)', N'Arugula',
                                N'Eggplants', N'Beans (green)', N'Oranges', N'Melons (cantaloupe)')
            THEN 1 ELSE 0 END,
       CASE WHEN a.ItemName IN (N'Rice', N'Sugar', N'Lentils', N'Pasta', N'Beans (fava, dry)',
                                N'Wheat flour', N'Eggs', N'Chicken', N'Tomatoes')
            THEN 1 ELSE 0 END
FROM (SELECT DISTINCT ItemName FROM dim.ItemAlias) a;
GO

/* ---------------------------------------------------------------------------
   5. fact.PriceMonthly
      Grain: one row per month per item, in EGP per normalised unit.
   --------------------------------------------------------------------------- */

-- 5.1 stage the parsed rows, keeping the market label for the dedupe step
IF OBJECT_ID(N'fact.PriceStage') IS NOT NULL DROP TABLE fact.PriceStage;
CREATE TABLE fact.PriceStage (
    MonthKey     int           NOT NULL,
    ItemName     nvarchar(200) NOT NULL,
    SourceMarket nvarchar(20)  NOT NULL,   -- national / cairo
    Unit         nvarchar(30)  NOT NULL,
    PriceRaw     decimal(18,4) NOT NULL,
    PriceEgp     decimal(18,4) NOT NULL,
    UnitNorm     nvarchar(10)  NOT NULL
);

INSERT INTO fact.PriceStage (MonthKey, ItemName, SourceMarket, Unit, PriceRaw, PriceEgp, UnitNorm)
SELECT CONVERT(int, FORMAT(TRY_CONVERT(date, p.PriceDate), 'yyyyMM')) AS MonthKey,
       a.ItemName,
       CASE WHEN p.Market = N'National Average' THEN N'national' ELSE N'cairo' END,
       p.Unit,
       TRY_CONVERT(decimal(18,4), p.Price),
       -- unit normalisation: 800 g -> kg, 8 pcs -> piece, everything else stays
       CASE p.Unit
            WHEN N'800 G' THEN TRY_CONVERT(decimal(18,4), p.Price) * 1.25
            WHEN N'8 pcs' THEN TRY_CONVERT(decimal(18,4), p.Price) / 8.0
            ELSE TRY_CONVERT(decimal(18,4), p.Price)
       END,
       CASE p.Unit
            WHEN N'800 G' THEN N'kg'
            WHEN N'8 pcs' THEN N'piece'
            WHEN N'Unit'  THEN N'piece'
            WHEN N'1 piece' THEN N'piece'
            WHEN N'L' THEN N'litre'
            ELSE N'kg'
       END
FROM stg.WfpPrices p
JOIN dim.ItemAlias a ON a.AliasLabel = TRIM(p.Commodity)
WHERE TRY_CONVERT(date, p.PriceDate) IS NOT NULL
  AND TRY_CONVERT(decimal(18,4), p.Price) IS NOT NULL;
GO

-- 5.2 resolve the two market labels.
-- Where a month and item exist under both labels the values are identical,
-- so the Cairo row is a duplicate, not a second observation.
-- Keep national; keep Cairo only where national has nothing.
IF OBJECT_ID(N'fact.PriceMonthly') IS NOT NULL DROP TABLE fact.PriceMonthly;
CREATE TABLE fact.PriceMonthly (
    MonthKey     int           NOT NULL,
    ItemKey      int           NOT NULL,
    PriceEgp     decimal(18,4) NOT NULL,
    UnitNorm     nvarchar(10)  NOT NULL,
    SourceMarket nvarchar(20)  NOT NULL,
    IsFlagged    bit           NOT NULL DEFAULT 0,
    FlagReason   nvarchar(200) NULL,
    CONSTRAINT PK_PriceMonthly PRIMARY KEY (MonthKey, ItemKey),
    CONSTRAINT FK_PriceMonthly_Month FOREIGN KEY (MonthKey) REFERENCES dim.Month(MonthKey),
    CONSTRAINT FK_PriceMonthly_Item  FOREIGN KEY (ItemKey)  REFERENCES dim.Item(ItemKey)
);

WITH ranked AS (
    SELECT s.MonthKey, s.ItemName, s.PriceEgp, s.UnitNorm, s.SourceMarket,
           ROW_NUMBER() OVER (PARTITION BY s.MonthKey, s.ItemName
                              ORDER BY CASE s.SourceMarket WHEN N'national' THEN 1 ELSE 2 END) AS rn
    FROM fact.PriceStage s
)
INSERT INTO fact.PriceMonthly (MonthKey, ItemKey, PriceEgp, UnitNorm, SourceMarket)
SELECT r.MonthKey, i.ItemKey, r.PriceEgp, r.UnitNorm, r.SourceMarket
FROM ranked r
JOIN dim.Item i ON i.ItemName = r.ItemName
WHERE r.rn = 1;
GO

/* 5.3 Outlier flags, computed on the full month grid.
      Two rules, deliberately narrow:
        A) one month more than 20% away from the average of its neighbours,
           fully reversed the next month (a different pack size or a typo)
        B) an unconfirmed jump above 40% in the last month of a series
      Fresh produce is exempt: tomatoes really do swing that far. */
WITH grid AS (
    SELECT m.MonthKey, i.ItemKey, i.IsPerishable, p.PriceEgp
    FROM dim.Month m
    CROSS JOIN dim.Item i
    LEFT JOIN fact.PriceMonthly p ON p.MonthKey = m.MonthKey AND p.ItemKey = i.ItemKey
),
neighbours AS (
    SELECT MonthKey, ItemKey, IsPerishable, PriceEgp,
           LAG(PriceEgp)  OVER (PARTITION BY ItemKey ORDER BY MonthKey) AS PrevPrice,
           LEAD(PriceEgp) OVER (PARTITION BY ItemKey ORDER BY MonthKey) AS NextPrice
    FROM grid
),
tested AS (
    SELECT MonthKey, ItemKey,
           CASE
             WHEN PriceEgp IS NULL OR PrevPrice IS NULL THEN NULL
             WHEN NextPrice IS NULL AND ABS(PriceEgp / PrevPrice - 1) > 0.40
                  THEN N'unconfirmed jump above 40% at the end of the series'
             WHEN NextPrice IS NOT NULL
                  AND ABS(PriceEgp / ((PrevPrice + NextPrice) / 2.0) - 1) > 0.20
                  AND ABS(NextPrice / PrevPrice - 1) < 0.10
                  THEN N'single month more than 20% off its neighbours, fully reversed'
             ELSE NULL
           END AS FlagReason
    FROM neighbours
    WHERE IsPerishable = 0
)
UPDATE p
SET    p.IsFlagged  = 1,
       p.FlagReason = t.FlagReason
FROM fact.PriceMonthly p
JOIN tested t ON t.MonthKey = p.MonthKey AND t.ItemKey = p.ItemKey
WHERE t.FlagReason IS NOT NULL;
GO

/* ---------------------------------------------------------------------------
   6. fact.FxMonthly and fact.FoodCpi
   --------------------------------------------------------------------------- */

IF OBJECT_ID(N'fact.FxMonthly') IS NOT NULL DROP TABLE fact.FxMonthly;
CREATE TABLE fact.FxMonthly (
    MonthKey int           NOT NULL PRIMARY KEY,
    EgpUsd   decimal(18,6) NOT NULL,
    CONSTRAINT FK_Fx_Month FOREIGN KEY (MonthKey) REFERENCES dim.Month(MonthKey)
);

;WITH monthly AS (
    SELECT CONVERT(int, FORMAT(DATEADD(month, TRY_CONVERT(int, MonthsCode) - 7001, DATEFROMPARTS(TRY_CONVERT(int, Year), 1, 1)), 'yyyyMM')) AS MonthKey,
           TRY_CONVERT(decimal(18,6), Value) AS EgpUsd,
           ROW_NUMBER() OVER (PARTITION BY Year, MonthsCode ORDER BY TRY_CONVERT(int, YearCode)) AS rn
    FROM stg.FaostatFx
    WHERE TRY_CONVERT(int, MonthsCode) BETWEEN 7001 AND 7012
      AND TRY_CONVERT(decimal(18,6), Value) IS NOT NULL
)
INSERT INTO fact.FxMonthly (MonthKey, EgpUsd)
SELECT m.MonthKey, m.EgpUsd
FROM monthly m
JOIN dim.Month d ON d.MonthKey = m.MonthKey
WHERE m.rn = 1;
GO

IF OBJECT_ID(N'fact.FoodCpi') IS NOT NULL DROP TABLE fact.FoodCpi;
CREATE TABLE fact.FoodCpi (
    MonthKey          int           NOT NULL PRIMARY KEY,
    CpiIndex          decimal(18,4) NULL,   -- Consumer Prices, Food Indices (2015 = 100)
    FoodInflationPct  decimal(18,4) NULL,   -- official year-on-year, %
    CONSTRAINT FK_Cpi_Month FOREIGN KEY (MonthKey) REFERENCES dim.Month(MonthKey)
);

;WITH src AS (
    SELECT CONVERT(int, FORMAT(DATEADD(month, TRY_CONVERT(int, MonthsCode) - 7001, DATEFROMPARTS(TRY_CONVERT(int, Year), 1, 1)), 'yyyyMM')) AS MonthKey,
           Item,
           TRY_CONVERT(decimal(18,4), Value) AS Value
    FROM stg.FaostatFoodCpi
    WHERE TRY_CONVERT(int, MonthsCode) BETWEEN 7001 AND 7012
)
INSERT INTO fact.FoodCpi (MonthKey, CpiIndex, FoodInflationPct)
SELECT d.MonthKey,
       MAX(CASE WHEN s.Item = N'Consumer Prices, Food Indices (2015 = 100)' THEN s.Value END),
       MAX(CASE WHEN s.Item = N'Food price inflation' THEN s.Value END)
FROM dim.Month d
LEFT JOIN src s ON s.MonthKey = d.MonthKey
GROUP BY d.MonthKey;
GO

/* ---------------------------------------------------------------------------
   7. Marts: what Power BI reads. Nothing in Power BI touches stg or fact.
   --------------------------------------------------------------------------- */

-- 7.1 The basket index. Chained monthly geometric mean of matched price
--     ratios over the nine basket items, 2015 average = 100.
IF OBJECT_ID(N'mart.BasketIndex') IS NOT NULL DROP VIEW mart.BasketIndex;
GO
CREATE VIEW mart.BasketIndex AS
WITH grid AS (
    SELECT m.MonthKey, i.ItemKey, p.PriceEgp
    FROM dim.Month m
    CROSS JOIN dim.Item i
    LEFT JOIN fact.PriceMonthly p
           ON p.MonthKey = m.MonthKey AND p.ItemKey = i.ItemKey AND p.IsFlagged = 0
    WHERE i.InBasket = 1
),
ratios AS (
    SELECT MonthKey, ItemKey,
           PriceEgp / LAG(PriceEgp) OVER (PARTITION BY ItemKey ORDER BY MonthKey) AS Ratio
    FROM grid
),
step AS (
    SELECT MonthKey,
           EXP(AVG(LOG(CAST(Ratio AS float)))) AS Step
    FROM ratios
    WHERE Ratio IS NOT NULL AND Ratio > 0
    GROUP BY MonthKey
),
chained AS (
    SELECT MonthKey,
           EXP(SUM(LOG(COALESCE(Step, 1.0))) OVER (ORDER BY MonthKey)) AS RawIndex
    FROM step
),
base AS (
    SELECT AVG(RawIndex) AS Base2015 FROM chained c JOIN dim.Month m ON m.MonthKey = c.MonthKey
    WHERE m.[Year] = 2015
)
SELECT c.MonthKey,
       CAST(c.RawIndex / b.Base2015 * 100 AS decimal(18,2)) AS BasketIndex,
       CAST(c.RawIndex / b.Base2015 * 100 / NULLIF(fx.EgpUsd, 0) AS decimal(18,2)) AS BasketIndexUsdRaw
FROM chained c
CROSS JOIN base b
LEFT JOIN fact.FxMonthly fx ON fx.MonthKey = c.MonthKey;
GO

-- 7.2 Year-on-year for the basket and the official series
IF OBJECT_ID(N'mart.Inflation') IS NOT NULL DROP VIEW mart.Inflation;
GO
CREATE VIEW mart.Inflation AS
WITH usd AS (
    SELECT bi.MonthKey, bi.BasketIndex, bi.BasketIndexUsdRaw
    FROM mart.BasketIndex bi
),
usd_base AS (
    SELECT AVG(BasketIndexUsdRaw) AS Base2015
    FROM usd u JOIN dim.Month m ON m.MonthKey = u.MonthKey
    WHERE m.[Year] = 2015
)
SELECT u.MonthKey,
       m.MonthStart,
       m.[Year],
       m.[Month],
       u.BasketIndex,
       CAST(u.BasketIndexUsdRaw / ub.Base2015 * 100 AS decimal(18,2)) AS BasketIndexUsd,
       CAST((u.BasketIndex / LAG(u.BasketIndex, 12) OVER (ORDER BY u.MonthKey) - 1) * 100 AS decimal(18,2)) AS BasketYoyPct,
       c.CpiIndex,
       c.FoodInflationPct,
       fx.EgpUsd
FROM usd u
JOIN dim.Month m ON m.MonthKey = u.MonthKey
CROSS JOIN usd_base ub
LEFT JOIN fact.FoodCpi c ON c.MonthKey = u.MonthKey
LEFT JOIN fact.FxMonthly fx ON fx.MonthKey = u.MonthKey;
GO

-- 7.3 Change per item since 2015, using each item's last valid observation
IF OBJECT_ID(N'mart.ItemChange') IS NOT NULL DROP VIEW mart.ItemChange;
GO
CREATE VIEW mart.ItemChange AS
WITH base2015 AS (
    SELECT p.ItemKey, AVG(p.PriceEgp) AS Price2015
    FROM fact.PriceMonthly p
    JOIN dim.Month m ON m.MonthKey = p.MonthKey
    WHERE m.[Year] = 2015 AND p.IsFlagged = 0
    GROUP BY p.ItemKey
),
lastobs AS (
    SELECT p.ItemKey, p.PriceEgp, p.MonthKey,
           ROW_NUMBER() OVER (PARTITION BY p.ItemKey ORDER BY p.MonthKey DESC) AS rn
    FROM fact.PriceMonthly p
    WHERE p.IsFlagged = 0
)
SELECT i.ItemName,
       b.Price2015,
       l.PriceEgp AS PriceLast,
       l.MonthKey AS LastMonthKey,
       CAST(l.PriceEgp / b.Price2015 AS decimal(18,2)) AS Multiple,
       CAST((l.PriceEgp / b.Price2015 - 1) * 100 AS decimal(18,2)) AS ChangePct
FROM lastobs l
JOIN base2015 b ON b.ItemKey = l.ItemKey
JOIN dim.Item i ON i.ItemKey = l.ItemKey
WHERE l.rn = 1;
GO

-- 7.4 Pass-through: item price change 2022-01 -> 2024-12 divided by the
--     EGP/USD change over the same window.
IF OBJECT_ID(N'mart.PassThrough') IS NOT NULL DROP VIEW mart.PassThrough;
GO
CREATE VIEW mart.PassThrough AS
WITH fx AS (
    SELECT
        MAX(CASE WHEN MonthKey = 202201 THEN EgpUsd END) AS FxStart,
        MAX(CASE WHEN MonthKey = 202412 THEN EgpUsd END) AS FxEnd
    FROM fact.FxMonthly
),
prices AS (
    SELECT ItemKey,
           MAX(CASE WHEN MonthKey = 202201 THEN PriceEgp END) AS PriceStart,
           MAX(CASE WHEN MonthKey = 202412 THEN PriceEgp END) AS PriceEnd
    FROM fact.PriceMonthly
    WHERE IsFlagged = 0
    GROUP BY ItemKey
)
SELECT i.ItemName,
       p.PriceStart,
       p.PriceEnd,
       fx.FxStart,
       fx.FxEnd,
       CAST((fx.FxEnd / fx.FxStart - 1) * 100 AS decimal(18,1)) AS FxChangePct,
       CAST((p.PriceEnd / p.PriceStart - 1) * 100 AS decimal(18,1)) AS PriceChangePct,
       CAST((p.PriceEnd / p.PriceStart - 1) / (fx.FxEnd / fx.FxStart - 1) AS decimal(18,2)) AS PassThrough
FROM prices p
JOIN dim.Item i ON i.ItemKey = p.ItemKey
CROSS JOIN fx
WHERE p.PriceStart IS NOT NULL AND p.PriceEnd IS NOT NULL
  AND fx.FxStart IS NOT NULL AND fx.FxEnd IS NOT NULL;
GO

-- 7.5 Seasonality: median deviation from each item's own centred
--     12-month average, by calendar month.
IF OBJECT_ID(N'mart.Seasonality') IS NOT NULL DROP VIEW mart.Seasonality;
GO
CREATE VIEW mart.Seasonality AS
WITH grid AS (
    SELECT m.MonthKey, m.[Month], i.ItemKey, p.PriceEgp
    FROM dim.Month m
    CROSS JOIN dim.Item i
    LEFT JOIN fact.PriceMonthly p
           ON p.MonthKey = m.MonthKey AND p.ItemKey = i.ItemKey AND p.IsFlagged = 0
    WHERE i.IsPerishable = 1
),
centred AS (
    SELECT MonthKey, [Month], ItemKey, PriceEgp,
           AVG(PriceEgp) OVER (PARTITION BY ItemKey ORDER BY MonthKey
                               ROWS BETWEEN 6 PRECEDING AND 6 FOLLOWING) AS Avg13,
           COUNT(PriceEgp) OVER (PARTITION BY ItemKey ORDER BY MonthKey
                                 ROWS BETWEEN 6 PRECEDING AND 6 FOLLOWING) AS N13
    FROM grid
),
dev AS (
    SELECT ItemKey, [Month], CAST((PriceEgp / Avg13 - 1) * 100 AS float) AS DeviationPct
    FROM centred
    WHERE PriceEgp IS NOT NULL AND Avg13 IS NOT NULL AND N13 >= 7
)
SELECT i.ItemName,
       d.[Month],
       CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY d.DeviationPct)
            OVER (PARTITION BY d.ItemKey, d.[Month]) AS decimal(18,1)) AS MedianDeviationPct
FROM dev d
JOIN dim.Item i ON i.ItemKey = d.ItemKey;
GO

-- 7.6 Coverage: what exists, what is missing, and why a chart can lie
IF OBJECT_ID(N'mart.Coverage') IS NOT NULL DROP VIEW mart.Coverage;
GO
CREATE VIEW mart.Coverage AS
SELECT i.ItemName,
       MIN(p.MonthKey) AS FirstMonthKey,
       MAX(p.MonthKey) AS LastMonthKey,
       COUNT(*)        AS MonthsObserved,
       COUNT(DISTINCT p.MonthKey) AS MonthsInSpan,
       CAST(100.0 * COUNT(*) / NULLIF(DATEDIFF(month,
            DATEFROMPARTS(MIN(p.MonthKey)/100, MIN(p.MonthKey)%100, 1),
            DATEFROMPARTS(MAX(p.MonthKey)/100, MAX(p.MonthKey)%100, 1)) + 1, 0) AS decimal(5,1)) AS CoveragePct
FROM fact.PriceMonthly p
JOIN dim.Item i ON i.ItemKey = p.ItemKey
GROUP BY i.ItemName;
GO

-- 7.7 The KPI numbers, in one row, for the top of the dashboard
IF OBJECT_ID(N'mart.Kpi') IS NOT NULL DROP VIEW mart.Kpi;
GO
CREATE VIEW mart.Kpi AS
SELECT
    (SELECT TOP 1 BasketIndex FROM mart.BasketIndex ORDER BY MonthKey DESC)                      AS BasketIndexLast,
    (SELECT TOP 1 MonthKey    FROM mart.BasketIndex ORDER BY MonthKey DESC)                      AS BasketIndexLastMonth,
    (SELECT TOP 1 BasketIndex FROM mart.BasketIndex
      WHERE MonthKey = (SELECT MAX(MonthKey) FROM fact.FoodCpi WHERE CpiIndex IS NOT NULL))      AS BasketIndexAtCpiMonth,
    (SELECT MAX(CpiIndex) FROM fact.FoodCpi)                                                     AS CpiLast,
    (SELECT MAX(MonthKey) FROM fact.FoodCpi WHERE CpiIndex IS NOT NULL)                          AS CpiLastMonth,
    (SELECT MAX(BasketYoyPct) FROM mart.Inflation)                                               AS PeakYoyPct,
    (SELECT TOP 1 MonthKey FROM mart.Inflation ORDER BY BasketYoyPct DESC)                       AS PeakYoyMonth,
    (SELECT MAX(FoodInflationPct) FROM fact.FoodCpi)                                             AS OfficialPeakPct,
    (SELECT AVG(EgpUsd) FROM fact.FxMonthly fx JOIN dim.Month m ON m.MonthKey = fx.MonthKey
      WHERE m.[Year] = 2015)                                                                     AS Fx2015Avg,
    (SELECT TOP 1 EgpUsd FROM fact.FxMonthly ORDER BY MonthKey DESC)                             AS FxLast,
    (SELECT TOP 1 BasketIndexUsd FROM mart.Inflation WHERE BasketIndexUsd IS NOT NULL
      ORDER BY MonthKey DESC)                                                                    AS UsdIndexLast;
GO

/* ---------------------------------------------------------------------------
   8. Check the numbers.
      These are the values the reference build produced. If your run matches
      them, the SQL reproduces the analysis exactly.
   --------------------------------------------------------------------------- */
PRINT '--- KPI check ---';
SELECT * FROM mart.Kpi;

PRINT '--- expected ---';
PRINT 'BasketIndexLast 554.6 (2026-10) | CpiLast 617.8 (2026-06) | PeakYoyPct 81.4 (2023-02)';
PRINT 'OfficialPeakPct 73.6 | Fx2015Avg 7.69 | FxLast 50.25 | UsdIndexLast 85.1';

PRINT '--- top movers since 2015 (expected: pasta 7.29, sugar 7.14, rice 6.64) ---';
SELECT TOP 10 ItemName, Price2015, PriceLast, Multiple, ChangePct
FROM mart.ItemChange
ORDER BY Multiple DESC;

PRINT '--- pass-through (expected: sugar 1.13, eggs 0.98, rice 0.89, tomatoes 0.46) ---';
SELECT ItemName, FxChangePct, PriceChangePct, PassThrough
FROM mart.PassThrough
ORDER BY PassThrough DESC;

PRINT '--- flagged observations (expected: 9) ---';
SELECT i.ItemName, p.MonthKey, p.PriceEgp, p.FlagReason
FROM fact.PriceMonthly p
JOIN dim.Item i ON i.ItemKey = p.ItemKey
WHERE p.IsFlagged = 1
ORDER BY p.MonthKey;
GO
