# Module 3 – dbt bronze and silver (75 min)

## Goal
Create the dbt project and build **bronze**, a 1:1 append-only copy of RAW, and **silver**: typed, cleaned, one row per key. Both are incremental from the first run. You'll see run 1 load everything and run 2 process only the delta.

## Why it matters
dbt turns SQL `SELECT`s into tables, in the right order, with the same code for DEV and PROD. Incremental models only process new rows, which keeps runs fast and cheap as data grows. Bronze gives dbt its own copy of RAW, so you can always rebuild silver without touching ingestion. Silver is the first place where data is trustworthy: real types, clean text, and one current row per customer, product, order and order line.

## Concepts in 6 lines
- **`materialized='incremental'`:** the first run creates the table; later runs only add or update rows.
- **`is_incremental()`** is true when the table already exists (and you didn't pass `--full-refresh`). Code inside `{% if is_incremental() %}` only runs then, so that's where the "only new rows" filter goes.
- **`{{ this }}`** is the model's own existing table, e.g. `SPORTSHOP_DEV.SILVER.SLV_ORDERS`.
- **`unique_key`** is the business key. With `incremental_strategy='merge'`, a row whose key already exists is **updated**, and a new key is **inserted**.
- **`append`** (bronze) just inserts. That's correct for a history copy.
- **`--full-refresh`** drops and rebuilds the table from everything upstream, ignoring `is_incremental()`.

## Step 1 – Project files
Create these files in your Git Workspace under `dbt_sportshop/`. All of them are also in your My Workspace under `My Workspace → sportshop/dbt_sportshop/`.

**`dbt_sportshop/dbt_project.yml`**
```yaml
name: 'sportshop'
version: '1.0.0'
config-version: 2
profile: 'sportshop'

model-paths: ["models"]
macro-paths: ["macros"]
test-paths: ["tests"]
target-path: "target"
clean-targets: ["target", "dbt_packages"]

models:
  sportshop:
    bronze:
      +schema: BRONZE
      +materialized: incremental
    silver:
      +schema: SILVER
      +materialized: incremental
```

**`dbt_sportshop/profiles.yml`**: the target chooses the database. In dbt Projects on Snowflake, dbt runs as your Snowflake user, so the docs say `account` and `user` aren't used.
```yaml
sportshop:
  target: dev
  outputs:
    dev:
      type: snowflake
      account: 'not needed'
      user: 'not needed'
      role: ACCOUNTADMIN
      warehouse: COMPUTE_WH_XS
      database: SPORTSHOP_DEV
      schema: BRONZE
      threads: 4
    prod:
      type: snowflake
      account: 'not needed'
      user: 'not needed'
      role: ACCOUNTADMIN
      warehouse: COMPUTE_WH_XS
      database: SPORTSHOP_PROD
      schema: BRONZE
      threads: 4
```

**`dbt_sportshop/macros/generate_schema_name.sql`**: without this macro, dbt would create a schema named `BRONZE_SILVER`.
```sql
{#- Use the folder's schema exactly (BRONZE, SILVER, GOLD) instead of dbt's default
    <target_schema>_<custom_schema>, e.g. BRONZE_SILVER. -#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim | upper }}
    {%- endif -%}
{%- endmacro %}
```

**`dbt_sportshop/models/sources.yml`**: tells dbt where RAW is. `target.database` makes it switch between DEV and PROD automatically.
```yaml
version: 2

sources:
  - name: raw
    description: Append-only landing tables loaded by COPY INTO (Module 2). All business columns are VARCHAR.
    database: "{{ target.database }}"   # SPORTSHOP_DEV or SPORTSHOP_PROD, chosen by --target
    schema: RAW
    tables:
      - name: customers
      - name: products
      - name: orders
      - name: order_items
```

## Step 2 – Bronze models (incremental append)
There are four files with the same pattern; only the table name changes.

**`dbt_sportshop/models/bronze/brz_orders.sql`**
```sql
-- Bronze: 1:1 copy of RAW.ORDERS. Append only the rows loaded since the last run.
{{ config(incremental_strategy='append') }}

select *
from {{ source('raw', 'orders') }}

{% if is_incremental() %}
where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
```

Create `brz_customers.sql`, `brz_products.sql` and `brz_order_items.sql` the same way, changing `'orders'` in `source(...)` to the matching table. Also add `models/bronze/_bronze.yml`:

```yaml
version: 2

models:
  - name: brz_customers
    description: 1:1 append-only copy of RAW.CUSTOMERS.
  - name: brz_products
    description: 1:1 append-only copy of RAW.PRODUCTS.
  - name: brz_orders
    description: 1:1 append-only copy of RAW.ORDERS.
  - name: brz_order_items
    description: 1:1 append-only copy of RAW.ORDER_ITEMS.
```

**Why filter on `_loaded_at`, not `updated_at`?** `_loaded_at` is when **we** received the row, and it only ever goes up. `updated_at` comes from the source and can be old. A file that arrives late with old timestamps would be missed by an `updated_at` filter, but is caught by `_loaded_at`.

## Step 3 – Silver models (incremental merge)
Each silver model does four things:
1. Reads the new bronze rows.
2. Casts and cleans the columns.
3. Keeps the latest row per key.
4. Refuses to let an older version overwrite a newer one.

**`dbt_sportshop/models/silver/slv_orders.sql`**
```sql
-- Silver: typed, cleaned, one row per order_id (latest updated_at wins, e.g. pending -> completed).
{{ config(incremental_strategy='merge', unique_key='order_id') }}

with new_rows as (
    select * from {{ ref('brz_orders') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(order_id))                                      as order_id,
        upper(trim(customer_id))                                   as customer_id,
        try_to_date(order_date, 'YYYY-MM-DD')                      as order_date,
        lower(trim(status))                                        as status,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by order_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
left join {{ this }} t on t.order_id = l.order_id
where t.order_id is null or l.updated_at > t.updated_at
{% endif %}
```

**`dbt_sportshop/models/silver/slv_order_items.sql`**
```sql
-- Silver: typed, cleaned, one row per order_item_id (latest updated_at wins).
{{ config(incremental_strategy='merge', unique_key='order_item_id') }}

with new_rows as (
    select * from {{ ref('brz_order_items') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(order_item_id))                                 as order_item_id,
        upper(trim(order_id))                                      as order_id,
        upper(trim(product_id))                                    as product_id,
        try_to_number(quantity, 10, 0)                             as quantity,
        try_to_number(unit_price, 10, 2)                           as unit_price,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by order_item_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
left join {{ this }} t on t.order_item_id = l.order_item_id
where t.order_item_id is null or l.updated_at > t.updated_at
{% endif %}
```

**`dbt_sportshop/models/silver/slv_customers.sql`**
```sql
-- Silver: typed, cleaned, one row per customer_id (latest updated_at wins).
{{ config(incremental_strategy='merge', unique_key='customer_id') }}

with new_rows as (
    select * from {{ ref('brz_customers') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(customer_id))                                   as customer_id,
        trim(first_name)                                           as first_name,
        trim(last_name)                                            as last_name,
        nullif(lower(trim(email)), '')                             as email,
        trim(city)                                                 as city,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by customer_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
-- Late-arriving data: never let an older version overwrite a newer one
left join {{ this }} t on t.customer_id = l.customer_id
where t.customer_id is null or l.updated_at > t.updated_at
{% endif %}
```

**`dbt_sportshop/models/silver/slv_products.sql`**
```sql
-- Silver: typed, cleaned, one row per product_id (latest updated_at wins).
{{ config(incremental_strategy='merge', unique_key='product_id') }}

with new_rows as (
    select * from {{ ref('brz_products') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(product_id))                                    as product_id,
        trim(product_name)                                         as product_name,
        trim(category)                                             as category,
        try_to_number(list_price, 10, 2)                           as list_price,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by product_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
left join {{ this }} t on t.product_id = l.product_id
where t.product_id is null or l.updated_at > t.updated_at
{% endif %}
```

**`dbt_sportshop/models/silver/_silver.yml`**
```yaml
version: 2

models:
  - name: slv_customers
    description: One row per customer, latest version. Types cast, text trimmed, email lower-case.
  - name: slv_products
    description: One row per product, latest version. list_price is NUMBER(10,2).
  - name: slv_orders
    description: One row per order, latest status. status is lower-case.
  - name: slv_order_items
    description: One row per order line. unit_price is the price paid (not the current list_price).
```

**Why `try_to_number` and not `::number`?** A hard cast stops the whole run on one bad value. `try_` returns NULL instead, and the dbt tests in Module 4 then report the NULL loudly. You stay in control of when the pipeline stops.

**Late-arriving data:** imagine a file arrives today containing O1003 as `pending` with an old `updated_at`. Silver already has O1003 as `completed`, which is newer. A plain merge would overwrite it with the older version. The final `left join ... where l.updated_at > t.updated_at` throws away incoming rows that are older than what silver already has. You'll test exactly this in the exercise.

## Step 4 – Run 1 (first run = full load)
1. Commit and push the files (**Changes** → "Module 3: bronze and silver" → **Commit** → **Push**).
2. In the Workspace toolbar, select the project `dbt_sportshop`, target **dev**, and command **Run**. Then run it.

**Expected output:** 8 models succeed, e.g. `OK created sql incremental model BRONZE.BRZ_ORDERS`, then `SILVER.SLV_ORDERS`, and `Completed successfully` at the end. dbt builds bronze first because silver uses `ref()` to read from it.

Because the tables didn't exist, `is_incremental()` was false. All the filter code was skipped and every row was loaded. Check:

```sql
SELECT 'brz_orders' AS model, COUNT(*) AS rows FROM SPORTSHOP_DEV.BRONZE.BRZ_ORDERS
UNION ALL SELECT 'slv_customers',   COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_CUSTOMERS
UNION ALL SELECT 'slv_products',    COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_PRODUCTS
UNION ALL SELECT 'slv_orders',      COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS
UNION ALL SELECT 'slv_order_items', COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_ORDER_ITEMS;
-- brz_orders 5 | slv_customers 4 | slv_products 5 | slv_orders 5 | slv_order_items 5
```

## Step 5 – Run 2 (only the delta)
Make the shop send new data, and load it into RAW (in a worksheet):

```sql
CALL SPORTSHOP_DEV.RAW.GENERATE_BATCH('delta');
CALL SPORTSHOP_DEV.RAW.LOAD_RAW();
-- customers=1 file(s) products=1 file(s) orders=1 file(s) order_items=1 file(s)
```

Before running dbt again, see what it **will** do: choose the command **Compile** and open `target/compiled/sportshop/models/silver/slv_orders.sql`. The `where _loaded_at > (select max(_loaded_at) ...)` and the `left join` now appear, because the table exists. Then **Run** again.

**Prove that only the delta was processed:**

```sql
-- Bronze: the old rows were not re-inserted; the new file's rows were appended once
SELECT _source_file, COUNT(*) AS rows, MIN(_loaded_at) AS loaded_at
FROM SPORTSHOP_DEV.BRONZE.BRZ_ORDERS
GROUP BY 1 ORDER BY 3;
-- orders/2026-01-31/orders_001.csv | 5
-- orders/2026-02-15/orders_002.csv | 4

-- Silver: O1003 was updated (merge), not duplicated
SELECT order_id, status, updated_at, _source_file
FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS
ORDER BY order_id;
-- 8 rows; O1003 = completed, updated_at 2026-02-02 08:00:00, from orders_002.csv
```

## Step 6 – `--full-refresh`
In the toolbar, add `--full-refresh` to the dbt arguments and **Run**. dbt rebuilds every table from scratch, using all of bronze, or all of RAW for bronze itself. The result must be **identical** to Step 5, which shows that the incremental logic and the full logic agree.

When to use it:
- you changed a model's logic and the old rows need recalculating;
- you added a column;
- an incremental table got out of sync.

> **Warning:** a full refresh recreates the table. That drops anything attached to it outside dbt, such as grants or the DMFs from Module 6. Module 6 shows how to make DMFs survive.

## Expected output after Step 5 (and Step 6)

| Table | Rows | Spot check |
|---|---|---|
| BRONZE.BRZ_CUSTOMERS / PRODUCTS / ORDERS / ORDER_ITEMS | 6 / 7 / 9 / 9 | Bronze keeps every version |
| SILVER.SLV_CUSTOMERS | 5 | C002 email = `ben.c@example.com` |
| SILVER.SLV_PRODUCTS | 6 | P003 list_price = `28.00` |
| SILVER.SLV_ORDERS | 8 | O1003 = `completed` |
| SILVER.SLV_ORDER_ITEMS | 9 | OI0003 unit_price still `25.00` (price paid) |

## Checkpoint query

```sql
SELECT
  (SELECT COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS)                                  AS orders,          -- 8
  (SELECT COUNT(*) - COUNT(DISTINCT order_id) FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS)      AS duplicate_keys,  -- 0
  (SELECT status FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS WHERE order_id = 'O1003')           AS o1003_status,    -- completed
  (SELECT SUM(i.quantity * i.unit_price)
     FROM SPORTSHOP_DEV.SILVER.SLV_ORDER_ITEMS i
     JOIN SPORTSHOP_DEV.SILVER.SLV_ORDERS o USING (order_id)
    WHERE o.status = 'completed')                                                         AS revenue;         -- 715.00
```

## Common mistakes

| Symptom | Cause | Fix |
|---|---|---|
| Schemas `BRONZE_SILVER`, `BRONZE_BRONZE` appear | `macros/generate_schema_name.sql` is missing or misnamed | Add the macro, drop the wrong schemas, and run again |
| `Source 'raw.orders' not found` / object does not exist | RAW tables are missing in this database | Run Module 2 for this database first |
| Run 2 duplicates rows in silver | `unique_key` missing, or the strategy is `append` | Use `incremental_strategy='merge', unique_key='<key>'` |
| Run 2 still processes everything | The `{% if is_incremental() %}` block is missing, or the filter uses the wrong column | Filter on `_loaded_at` against `{{ this }}` |
| Changing a model has no effect on old rows | Incremental only touches new rows | Run once with `--full-refresh` |
| Silver `unit_price` is NULL | The value isn't a valid number, or the column was renamed at the source | Expected in scenario B, where Module 4's `not_null` test catches it |

## Exercise
Test the late-arriving protection. Insert an **old** version of O1003 (`pending`, `updated_at` 2026-01-20) directly into RAW, as if a delayed file just arrived. Run dbt and prove that silver still says `completed`, while bronze kept the late row.

<details><summary>Solution</summary>

```sql
INSERT INTO SPORTSHOP_DEV.RAW.ORDERS
  (order_id, customer_id, order_date, status, updated_at, _source_file, _file_row_number, _loaded_at)
VALUES
  ('O1003', 'C003', '2026-01-15', 'pending', '2026-01-20 09:00:00',
   'orders/manual/late_arrival.csv', 1, CURRENT_TIMESTAMP());
```

Run dbt (**Run**, target dev), then:

```sql
SELECT status, updated_at FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS WHERE order_id = 'O1003';
-- completed | 2026-02-02 08:00:00   (the late, older row was ignored)

SELECT status, updated_at, _source_file FROM SPORTSHOP_DEV.BRONZE.BRZ_ORDERS
WHERE order_id = 'O1003' ORDER BY _loaded_at;
-- 3 rows: pending (initial), completed (delta), pending (late_arrival) - bronze keeps history
```

Clean up afterwards so later modules match the expected numbers:

```sql
DELETE FROM SPORTSHOP_DEV.RAW.ORDERS WHERE _source_file = 'orders/manual/late_arrival.csv';
```

Then **Run** with `--full-refresh`. This rebuilds bronze without the row, and silver is back to 8 orders.
</details>
