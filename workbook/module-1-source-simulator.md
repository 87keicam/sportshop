# Module 1 – Source simulator (30 min)

## Goal
Create `GENERATE_BATCH(batch_name)`, a Python stored procedure that acts as the shop's sales system and drops CSV files into the landing stage.

## Why it matters
Real pipelines start with files you don't control, arriving in folders by date. A simulator gives everyone the same files, so every result in this workbook can be checked exactly. Each batch is a separate call, so you decide when "new data arrives". Python is only the tool here; what you need to understand is which files appear where.

## How the script works (briefly)
- **`BATCHES`** is a dictionary. Each batch name maps to a list of files: table, date folder, file name and the CSV text. It's all hard-coded, with no random values.
- **`main()`** looks up the batch and writes each file with `session.file.put_stream(...)` to `@<db>.RAW.SHOP_STAGE/<table>/<date>/<file>.csv`.
- **The stage** is the one in the procedure's own database. Calling `SPORTSHOP_DEV.RAW.GENERATE_BATCH` writes to DEV; the PROD copy writes to PROD.
- **`overwrite=True`**: running the same batch twice rewrites identical files. In Module 2 you'll see that COPY INTO still loads them only once.
- **`auto_compress=False`** keeps the files as plain `.csv`, so the file names match the plan.

## Step 1 – Create the procedure
File: `sportshop/setup/01_generate_batch.sql`. Run the whole file in a worksheet.

<details><summary>Full file (136 lines)</summary>

```sql
-- Module 1: source simulator.
-- GENERATE_BATCH(batch_name) plays the shop's sales system: it writes hard-coded
-- CSV files (with headers) to @RAW.SHOP_STAGE/<table>/<YYYY-MM-DD>/<file>.csv.
-- Run this script once per database (SPORTSHOP_DEV now, SPORTSHOP_PROD in Module 5).
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH_XS;
USE SCHEMA SPORTSHOP_DEV.RAW;   -- change to SPORTSHOP_PROD.RAW for PROD

-- Preview format: reads staged files line by line. CSV_FF can't be used for
-- SELECT ... FROM @stage, because PARSE_HEADER only works in COPY / INFER_SCHEMA.
CREATE FILE FORMAT IF NOT EXISTS LINE_FF
  TYPE = CSV FIELD_DELIMITER = NONE RECORD_DELIMITER = '\n'
  COMMENT = 'Read staged files line by line (preview only)';

CREATE OR REPLACE PROCEDURE GENERATE_BATCH(BATCH_NAME VARCHAR)
  RETURNS VARCHAR
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('snowflake-snowpark-python')
  HANDLER = 'main'
  COMMENT = 'Sportshop source simulator: writes one hard-coded batch of CSV files to RAW.SHOP_STAGE'
AS
$$
import io

# batch -> list of (table, date folder, file name, CSV text). Hard-coded, no randomness.
BATCHES = {
    "initial": [
        ("customers", "2026-01-31", "customers_001.csv",
         "customer_id,first_name,last_name,email,city,updated_at\n"
         "C001,Anna,Berg,anna.berg@example.com,Oslo,2026-01-01 08:00:00\n"
         "C002,Ben,Carter,ben.carter@example.com,Bergen,2026-01-01 08:00:00\n"
         "C003,Clara,Diaz,clara.diaz@example.com,Oslo,2026-01-01 08:00:00\n"
         "C004,David,Evans,david.evans@example.com,Trondheim,2026-01-01 08:00:00\n"),
        ("products", "2026-01-31", "products_001.csv",
         "product_id,product_name,category,list_price,updated_at\n"
         "P001,Running Shoes,Footwear,120.00,2026-01-01 08:00:00\n"
         "P002,Football,Equipment,30.00,2026-01-01 08:00:00\n"
         "P003,Yoga Mat,Fitness,25.00,2026-01-01 08:00:00\n"
         "P004,Tennis Racket,Equipment,150.00,2026-01-01 08:00:00\n"
         "P005,Water Bottle,Accessories,10.00,2026-01-01 08:00:00\n"),
        ("orders", "2026-01-31", "orders_001.csv",
         "order_id,customer_id,order_date,status,updated_at\n"
         "O1001,C001,2026-01-05,completed,2026-01-05 10:00:00\n"
         "O1002,C002,2026-01-10,completed,2026-01-10 11:00:00\n"
         "O1003,C003,2026-01-15,pending,2026-01-15 12:00:00\n"
         "O1004,C001,2026-01-20,completed,2026-01-20 13:00:00\n"
         "O1005,C004,2026-01-25,cancelled,2026-01-25 14:00:00\n"),
        ("order_items", "2026-01-31", "order_items_001.csv",
         "order_item_id,order_id,product_id,quantity,unit_price,updated_at\n"
         "OI0001,O1001,P001,1,120.00,2026-01-05 10:00:00\n"
         "OI0002,O1002,P002,2,30.00,2026-01-10 11:00:00\n"
         "OI0003,O1003,P003,1,25.00,2026-01-15 12:00:00\n"
         "OI0004,O1004,P004,1,150.00,2026-01-20 13:00:00\n"
         "OI0005,O1005,P001,1,120.00,2026-01-25 14:00:00\n"),
    ],
    "delta": [
        ("customers", "2026-02-15", "customers_002.csv",
         "customer_id,first_name,last_name,email,city,updated_at\n"
         "C005,Emma,Fischer,emma.fischer@example.com,Stavanger,2026-02-01 09:00:00\n"
         "C002,Ben,Carter,ben.c@example.com,Bergen,2026-02-01 09:30:00\n"),
        ("products", "2026-02-15", "products_002.csv",
         "product_id,product_name,category,list_price,updated_at\n"
         "P006,Cycling Helmet,Equipment,80.00,2026-02-01 09:00:00\n"
         "P003,Yoga Mat,Fitness,28.00,2026-02-01 09:30:00\n"),
        ("orders", "2026-02-15", "orders_002.csv",
         "order_id,customer_id,order_date,status,updated_at\n"
         "O1003,C003,2026-01-15,completed,2026-02-02 08:00:00\n"
         "O1006,C005,2026-02-03,completed,2026-02-03 10:00:00\n"
         "O1007,C002,2026-02-10,completed,2026-02-10 15:00:00\n"
         "O1008,C003,2026-02-14,pending,2026-02-14 16:00:00\n"),
        ("order_items", "2026-02-15", "order_items_002.csv",
         "order_item_id,order_id,product_id,quantity,unit_price,updated_at\n"
         "OI0006,O1006,P006,1,80.00,2026-02-03 10:00:00\n"
         "OI0007,O1006,P005,4,10.00,2026-02-03 10:00:00\n"
         "OI0008,O1007,P001,2,120.00,2026-02-10 15:00:00\n"
         "OI0009,O1008,P003,1,28.00,2026-02-14 16:00:00\n"),
    ],
    # A: unclosed quote -> fails at COPY INTO
    "broken_a": [
        ("orders", "2026-03-01", "orders_broken_a.csv",
         "order_id,customer_id,order_date,status,updated_at\n"
         'O1009,C001,2026-03-01,"completed,2026-03-01 09:00:00\n'),
    ],
    # B: source renamed unit_price -> price; MATCH_BY_COLUMN_NAME loads unit_price as NULL
    "broken_b": [
        ("orders", "2026-03-02", "orders_broken_b.csv",
         "order_id,customer_id,order_date,status,updated_at\n"
         "O1009,C004,2026-03-02,completed,2026-03-02 10:00:00\n"),
        ("order_items", "2026-03-02", "order_items_broken_b.csv",
         "order_item_id,order_id,product_id,quantity,price,updated_at\n"
         "OI0010,O1009,P002,1,30.00,2026-03-02 10:00:00\n"),
    ],
    # D: unknown status + orphan order_item
    "broken_d": [
        ("orders", "2026-03-03", "orders_broken_d.csv",
         "order_id,customer_id,order_date,status,updated_at\n"
         "O1010,C001,2026-03-03,shipped,2026-03-03 11:00:00\n"),
        ("order_items", "2026-03-03", "order_items_broken_d.csv",
         "order_item_id,order_id,product_id,quantity,unit_price,updated_at\n"
         "OI0011,O9999,P001,1,120.00,2026-03-03 11:00:00\n"),
    ],
    # E: null email + negative price (caught by DMFs, not dbt tests)
    "broken_e": [
        ("customers", "2026-03-04", "customers_broken_e.csv",
         "customer_id,first_name,last_name,email,city,updated_at\n"
         "C006,Frank,Green,,Bergen,2026-03-04 09:00:00\n"),
        ("orders", "2026-03-04", "orders_broken_e.csv",
         "order_id,customer_id,order_date,status,updated_at\n"
         "O1011,C005,2026-03-04,completed,2026-03-04 12:00:00\n"),
        ("order_items", "2026-03-04", "order_items_broken_e.csv",
         "order_item_id,order_id,product_id,quantity,unit_price,updated_at\n"
         "OI0012,O1011,P005,1,-10.00,2026-03-04 12:00:00\n"),
    ],
}

def main(session, batch_name):
    batch = (batch_name or "").strip().lower()
    if batch not in BATCHES:
        raise ValueError(f"Unknown batch '{batch_name}'. Use one of: {', '.join(BATCHES)}")

    # The stage lives in the same database/schema as this procedure.
    db, schema = session.sql("SELECT CURRENT_DATABASE(), CURRENT_SCHEMA()").collect()[0]
    stage = f"@{db}.{schema}.SHOP_STAGE"

    written = []
    for table, day, file_name, text in BATCHES[batch]:
        path = f"{stage}/{table}/{day}/{file_name}"
        # overwrite=True: re-running a batch rewrites identical files,
        # so COPY INTO still sees them as already loaded (Module 2).
        session.file.put_stream(io.BytesIO(text.encode("utf-8")), path,
                                auto_compress=False, overwrite=True)
        written.append(f"{table}/{day}/{file_name}")
    return f"Batch '{batch}': wrote {len(written)} file(s) to {stage}: " + ", ".join(written)
$$;
```
</details>

## Step 2 – Generate the first batch
Only generate `initial` now. You'll generate `delta` in Module 3, and the broken batches only in the failure lab.

```sql
CALL SPORTSHOP_DEV.RAW.GENERATE_BATCH('initial');
```

## Step 3 – Look at the files

```sql
LIST @SPORTSHOP_DEV.RAW.SHOP_STAGE;

-- Read the files line by line (header included)
SELECT METADATA$FILENAME AS file_name,
       METADATA$FILE_ROW_NUMBER AS line_no,
       $1 AS line
FROM @SPORTSHOP_DEV.RAW.SHOP_STAGE (FILE_FORMAT => 'SPORTSHOP_DEV.RAW.LINE_FF')
ORDER BY file_name, line_no;
```

## Expected output
I tested this on your account:

```
Batch 'initial': wrote 4 file(s) to @SPORTSHOP_DEV.RAW.SHOP_STAGE: customers/2026-01-31/customers_001.csv,
products/2026-01-31/products_001.csv, orders/2026-01-31/orders_001.csv, order_items/2026-01-31/order_items_001.csv
```

- `LIST` shows 4 files.
- The preview query returns 24 lines: 4 headers plus 4 customers, 5 products, 5 orders and 5 order items.

## Checkpoint query

```sql
SELECT SPLIT_PART(METADATA$FILENAME, '/', 1) AS table_name,
       COUNT(*) - 1 AS data_rows          -- minus the header line
FROM @SPORTSHOP_DEV.RAW.SHOP_STAGE (FILE_FORMAT => 'SPORTSHOP_DEV.RAW.LINE_FF')
GROUP BY 1 ORDER BY 1;
-- customers 4 | order_items 5 | orders 5 | products 5
```

## Common mistakes

| Symptom | Cause | Fix |
|---|---|---|
| `"PARSE_HEADER" is only allowed for CSV INFER_SCHEMA and MATCH_BY_COLUMN_NAME` | `CSV_FF` was used in a `SELECT ... FROM @stage` | Use `LINE_FF` to preview files. `CSV_FF` is only for COPY INTO. |
| `Unknown batch 'Initial '`... | Typo in the batch name | Names are trimmed and case-insensitive, but must be one of the six. The error lists them. |
| Files land in the wrong database | You called the procedure in the other database | Always call it fully qualified, e.g. `SPORTSHOP_DEV.RAW.GENERATE_BATCH` |
| Files end in `.csv.gz` | `auto_compress` was removed | Keep `auto_compress=False` |
| You generated all batches "to try them" | Broken files now sit in the stage and will break Module 2 | `REMOVE @SPORTSHOP_DEV.RAW.SHOP_STAGE;` then `CALL ... ('initial')` again |

## Exercise
Without loading anything, find out which **completed** order in `initial` has the highest value. Read the staged files with SQL only.

<details><summary>Solution</summary>

```sql
WITH lines AS (
  SELECT METADATA$FILENAME AS f, SPLIT($1, ',') AS c
  FROM @SPORTSHOP_DEV.RAW.SHOP_STAGE (FILE_FORMAT => 'SPORTSHOP_DEV.RAW.LINE_FF')
  WHERE METADATA$FILE_ROW_NUMBER > 1           -- skip header
),
orders AS (SELECT c[0]::STRING AS order_id, c[3]::STRING AS status
           FROM lines WHERE f LIKE 'orders/%'),
items  AS (SELECT c[1]::STRING AS order_id, c[3]::INT * c[4]::NUMBER(10,2) AS amount
           FROM lines WHERE f LIKE 'order_items/%')
SELECT o.order_id, SUM(i.amount) AS order_value
FROM orders o JOIN items i USING (order_id)
WHERE o.status = 'completed'
GROUP BY 1 ORDER BY 2 DESC LIMIT 1;
-- O1004 | 150.00
```
</details>
