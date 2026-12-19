# Module 2 – Ingestion (60 min)

## Goal
Load the staged CSV files into append-only RAW tables with `COPY INTO`, prove that reloading is safe, check loads with `COPY_HISTORY`, then automate loading with a scheduled Task.

## Why it matters
RAW is your untouched copy of what the source sent. If anything downstream breaks, you can always rebuild from it. Keeping every business column as VARCHAR means a type problem never stops a load; you fix types later in silver. The metadata columns tell you which file and line every row came from, which is how you trace bad data back to its source. Idempotent loads mean a retry or a double-triggered Task never creates duplicates.

## Step 1 – Create the RAW tables
File: `sportshop/setup/02_raw_tables.sql`

```sql
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH_XS;
USE SCHEMA SPORTSHOP_DEV.RAW;   -- change to SPORTSHOP_PROD.RAW for PROD

-- Needed for INCLUDE_METADATA with CSV (no-op if 00_setup.sql already set it)
ALTER FILE FORMAT CSV_FF SET ERROR_ON_COLUMN_COUNT_MISMATCH = FALSE;

CREATE TABLE IF NOT EXISTS CUSTOMERS (
  customer_id VARCHAR, first_name VARCHAR, last_name VARCHAR,
  email VARCHAR, city VARCHAR, updated_at VARCHAR,
  _source_file VARCHAR, _file_row_number NUMBER, _loaded_at TIMESTAMP_LTZ);

CREATE TABLE IF NOT EXISTS PRODUCTS (
  product_id VARCHAR, product_name VARCHAR, category VARCHAR,
  list_price VARCHAR, updated_at VARCHAR,
  _source_file VARCHAR, _file_row_number NUMBER, _loaded_at TIMESTAMP_LTZ);

CREATE TABLE IF NOT EXISTS ORDERS (
  order_id VARCHAR, customer_id VARCHAR, order_date VARCHAR,
  status VARCHAR, updated_at VARCHAR,
  _source_file VARCHAR, _file_row_number NUMBER, _loaded_at TIMESTAMP_LTZ);

CREATE TABLE IF NOT EXISTS ORDER_ITEMS (
  order_item_id VARCHAR, order_id VARCHAR, product_id VARCHAR,
  quantity VARCHAR, unit_price VARCHAR, updated_at VARCHAR,
  _source_file VARCHAR, _file_row_number NUMBER, _loaded_at TIMESTAMP_LTZ);
```

The `ALTER FILE FORMAT` line is there because the Snowflake docs require it: a CSV load that uses `INCLUDE_METADATA` must set `ERROR_ON_COLUMN_COUNT_MISMATCH = FALSE`. Our tables have 3 more columns than the files. I've also added this option to `00_setup.sql` and set it on both of your file formats.

## Step 2 – Load one table manually
File: `sportshop/setup/03_copy_into.sql`. Make sure Module 1 Step 2 has run, so the `initial` files are in the stage.

```sql
USE SCHEMA SPORTSHOP_DEV.RAW;

COPY INTO ORDERS
  FROM @SHOP_STAGE/orders/
  FILE_FORMAT = (FORMAT_NAME = 'CSV_FF')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE          -- header names -> table columns
  INCLUDE_METADATA = (
    _source_file     = METADATA$FILENAME,
    _file_row_number = METADATA$FILE_ROW_NUMBER,
    _loaded_at       = METADATA$START_SCAN_TIME)
  ON_ERROR = ABORT_STATEMENT;                      -- any bad row fails the whole statement
```

The four settings that matter here:
- **`MATCH_BY_COLUMN_NAME`** matches columns by the header name, not by position. So the column order in the file doesn't matter. The downside is that a renamed column silently becomes NULL, which is failure-lab scenario B.
- **`INCLUDE_METADATA`** fills our three `_` columns. Snowflake only allows it together with `MATCH_BY_COLUMN_NAME`.
- **`FROM @SHOP_STAGE/orders/`** reads every file under that folder, including the dated subfolders.
- **`ON_ERROR`** decides what happens when a row is bad. The options are compared after Step 6.

**Expected output** (one row per file):

| file | status | rows_parsed | rows_loaded | errors_seen |
|---|---|---|---|---|
| shop_stage/orders/2026-01-31/orders_001.csv | LOADED | 5 | 5 | 0 |

## Step 3 – Prove idempotency
Run **exactly the same statement** again:

```sql
COPY INTO ORDERS
  FROM @SHOP_STAGE/orders/
  FILE_FORMAT = (FORMAT_NAME = 'CSV_FF')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
  INCLUDE_METADATA = (
    _source_file     = METADATA$FILENAME,
    _file_row_number = METADATA$FILE_ROW_NUMBER,
    _loaded_at       = METADATA$START_SCAN_TIME)
  ON_ERROR = ABORT_STATEMENT;
```

**Expected output:** `Copy executed with 0 files processed.` `SELECT COUNT(*) FROM ORDERS;` still returns **5**.

**Why nothing was loaded:** every table keeps **load metadata**, a record of which files it has loaded and a checksum of each one, kept for 64 days. COPY skips any file it has already loaded unchanged. That's why `GENERATE_BATCH` rewriting identical files is harmless.

**What `FORCE = TRUE` does:** it ignores the load metadata and loads every file again. Here that would give 10 rows in ORDERS, with every order twice. Only use it after you've removed the rows yourself, for example to reload a file that was fixed.

> Two more ways to lose the load metadata: recreating the table (`CREATE OR REPLACE TABLE`) or running `TRUNCATE TABLE` both reset it. The next COPY then reloads every file in the stage.

## Step 4 – Load all four tables with one procedure
Add this to `sportshop/setup/03_copy_into.sql`. It runs the same COPY for each table, and the Task will call it later.

```sql
CREATE OR REPLACE PROCEDURE LOAD_RAW()
  RETURNS VARCHAR
  LANGUAGE SQL
  COMMENT = 'COPY INTO all four RAW tables from RAW.SHOP_STAGE'
AS
$$
DECLARE
  tables ARRAY DEFAULT ['customers', 'products', 'orders', 'order_items'];
  db VARCHAR DEFAULT CURRENT_DATABASE();   -- the procedure's own database (DEV or PROD)
  t VARCHAR;
  files_loaded INTEGER;
  summary VARCHAR DEFAULT '';
BEGIN
  FOR i IN 0 TO ARRAY_SIZE(:tables) - 1 DO
    t := :tables[i];
    EXECUTE IMMEDIATE
      'COPY INTO ' || :db || '.RAW.' || :t ||
      ' FROM @' || :db || '.RAW.SHOP_STAGE/' || :t || '/' ||
      ' FILE_FORMAT = (FORMAT_NAME = ''' || :db || '.RAW.CSV_FF'')' ||
      ' MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE' ||
      ' INCLUDE_METADATA = (_source_file = METADATA$FILENAME,' ||
      ' _file_row_number = METADATA$FILE_ROW_NUMBER, _loaded_at = METADATA$START_SCAN_TIME)' ||
      ' ON_ERROR = ABORT_STATEMENT';
    -- COPY returns one row per file, or a single status row when 0 files were processed
    SELECT COUNT_IF("status" = 'LOADED') INTO :files_loaded FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
    summary := summary || t || '=' || files_loaded || ' file(s) ';
  END FOR;
  RETURN TRIM(summary);
END;
$$;

CALL LOAD_RAW();
```

**Expected output:** `customers=1 file(s) products=1 file(s) orders=0 file(s) order_items=1 file(s)`. Orders shows 0 because Step 2 already loaded that file.

## Step 5 – Check loads with COPY_HISTORY

```sql
SELECT table_name, file_name, status, row_count, row_parsed, first_error_message, last_load_time
FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
  TABLE_NAME => 'SPORTSHOP_DEV.RAW.ORDERS',
  START_TIME => DATEADD('hour', -24, CURRENT_TIMESTAMP())))
ORDER BY last_load_time;
```

**Expected output:** `orders/2026-01-31/orders_001.csv | Loaded | 5 | 5 | NULL | <time>`. There is only one row, because the second run loaded nothing.

> `COPY_HISTORY` lists files that were loaded, partly loaded or skipped. A COPY that fails with `ON_ERROR = ABORT_STATEMENT` loads nothing and returns an error to whoever ran it. You'll see this in scenario A: for an aborted load, look at the error message (or `TASK_HISTORY`), not at `COPY_HISTORY`.

## Step 6 – Automate with a scheduled Task
File: `sportshop/setup/04_task.sql`

```sql
CREATE OR REPLACE TASK TASK_LOAD_RAW
  WAREHOUSE = COMPUTE_WH_XS
  SCHEDULE  = '10 MINUTE'
  COMMENT   = 'Loads new files from RAW.SHOP_STAGE into RAW tables'
AS
  CALL LOAD_RAW();

ALTER TASK TASK_LOAD_RAW RESUME;   -- tasks are created suspended
EXECUTE TASK TASK_LOAD_RAW;        -- run once now instead of waiting 10 minutes

-- Wait ~30 seconds, then check: SCHEDULED -> EXECUTING -> SUCCEEDED / FAILED
SELECT name, state, error_message, scheduled_time, completed_time
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'TASK_LOAD_RAW'))
ORDER BY scheduled_time DESC
LIMIT 5;

-- End of module: stop the schedule
ALTER TASK TASK_LOAD_RAW SUSPEND;
SHOW TASKS LIKE 'TASK_LOAD_RAW';   -- state = suspended
```

**Expected output:** the latest run shows `SUCCEEDED` after about 5–10 seconds on your account. No new files exist, so it loads 0 files. That is the idempotency again, now running automatically.

**Suspend the Task before you leave this module.** Each run wakes up the warehouse. From Module 3 on, we load new batches by calling `LOAD_RAW()` ourselves.

## ON_ERROR options

| Option | Behaviour | Use when |
|---|---|---|
| `ABORT_STATEMENT` (default for COPY) | The first bad row fails the whole statement; nothing is loaded | You want loud failures (this workshop) |
| `CONTINUE` | Loads good rows and skips bad rows | Partial data is acceptable and you review errors afterwards |
| `SKIP_FILE` (default for Snowpipe) | Skips any file that has an error and loads the rest | A file is all-or-nothing, but other files may load |
| `SKIP_FILE_<n>` / `SKIP_FILE_<n>%` | Skips a file only once it has n errors, or n % bad rows | You can tolerate a little noise |

With `ABORT_STATEMENT`, `LOAD_RAW` stops at the first bad file, and later tables are not loaded in that run. In the failure lab you'll see why this is useful: it blocks the bad file until you fix it.

## Ingestion options compared (explanation only)

| Method | Latency | How it runs | Use when |
|---|---|---|---|
| **COPY INTO** (+ Task) | Minutes to hours (your schedule) | Your warehouse, batch | Files arrive in batches, and you want full control and simple cost (this workshop) |
| **Snowpipe** | About a minute after the file lands | Serverless; triggered by cloud events or a REST call | A steady flow of files to load automatically, with no warehouse to manage |
| **Snowpipe Streaming** | Seconds | Rows are sent through an SDK or API; no files | Events, IoT or Kafka, where rows arrive one by one |
| **Connectors** (Kafka, databases, SaaS, Openflow) | Depends on the connector | Managed by Snowflake or a partner | The source is a known system and you don't want to write ingestion code |

## Checkpoint query

```sql
SELECT 'customers' AS t, COUNT(*) AS rows, COUNT(DISTINCT _source_file) AS files FROM SPORTSHOP_DEV.RAW.CUSTOMERS
UNION ALL SELECT 'products',    COUNT(*), COUNT(DISTINCT _source_file) FROM SPORTSHOP_DEV.RAW.PRODUCTS
UNION ALL SELECT 'orders',      COUNT(*), COUNT(DISTINCT _source_file) FROM SPORTSHOP_DEV.RAW.ORDERS
UNION ALL SELECT 'order_items', COUNT(*), COUNT(DISTINCT _source_file) FROM SPORTSHOP_DEV.RAW.ORDER_ITEMS;
-- customers 4|1, products 5|1, orders 5|1, order_items 5|1

SELECT order_id, status, _source_file, _file_row_number, _loaded_at
FROM SPORTSHOP_DEV.RAW.ORDERS ORDER BY order_id;
-- O1001 ... O1005, all from orders/2026-01-31/orders_001.csv, _file_row_number 1..5
```

`_file_row_number` counts data rows only, so the header is not row 1.

## Common mistakes

| Symptom | Cause | Fix |
|---|---|---|
| `Number of columns in file (6) does not match that of the corresponding table (9)` | `ERROR_ON_COLUMN_COUNT_MISMATCH` is still TRUE | Run the `ALTER FILE FORMAT` from Step 1 |
| `INCLUDE_METADATA` error | `MATCH_BY_COLUMN_NAME` is missing | `INCLUDE_METADATA` only works together with it |
| Every column is NULL | `PARSE_HEADER = FALSE`, so column names are never matched | Use `CSV_FF` from Module 0 |
| Duplicate rows in RAW | `FORCE = TRUE`, or the table was recreated or truncated and loaded again | Rebuild RAW: `CREATE OR REPLACE TABLE`, then `CALL LOAD_RAW()` once |
| The Task never runs | It was not resumed (tasks start suspended) | `ALTER TASK ... RESUME`, or `EXECUTE TASK` for a single run |
| Credits keep being used after the module | The Task was left running | `ALTER TASK TASK_LOAD_RAW SUSPEND;` |

## Exercise
Without changing any data, find out what `FORCE = TRUE` **would** load for `ORDERS`. Then prove the table still has 5 rows.

*Hint:* `VALIDATION_MODE` checks the files without loading them. Snowflake doesn't allow it together with `INCLUDE_METADATA`, so leave that option out for this check.

<details><summary>Solution</summary>

```sql
COPY INTO SPORTSHOP_DEV.RAW.ORDERS
  FROM @SPORTSHOP_DEV.RAW.SHOP_STAGE/orders/
  FILE_FORMAT = (FORMAT_NAME = 'SPORTSHOP_DEV.RAW.CSV_FF')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
  FORCE = TRUE
  VALIDATION_MODE = RETURN_ALL_ERRORS;   -- checks the files, loads nothing
-- 0 rows returned = the 5 rows would load again without errors (as duplicates)

SELECT COUNT(*) FROM SPORTSHOP_DEV.RAW.ORDERS;   -- still 5
```
</details>
