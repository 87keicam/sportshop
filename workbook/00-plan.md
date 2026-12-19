# Sports Shop Pipeline Workbook: Plan for Approval

As you asked, this first part has only the outline, architecture, repo structure, full sample data and my questions. I have not checked the docs yet. I will check them for each feature as I write each module, and I will mark anything your account type doesn't support (see "Features I will check" below).

---

## 1. Module outline

| # | Module | What the learner builds | Time |
|---|---|---|---|
| 0 | Setup | Roles, XS warehouse, `SPORTSHOP_DEV` / `SPORTSHOP_PROD`, 5 schemas each, stage, file format | 30 min |
| 1 | Source simulator | `GENERATE_BATCH(batch_name)` Snowpark procedure that writes dated CSVs to the stage | 30 min |
| 2 | Ingestion | RAW tables (all VARCHAR plus metadata columns), manual `COPY INTO`, idempotency proof, `FORCE`, `ON_ERROR`, `COPY_HISTORY`, a scheduled Task (suspended at the end), comparison of COPY vs Snowpipe vs Streaming vs connectors | 60 min |
| 3 | dbt bronze and silver | dbt project in Workspaces, sources, bronze (incremental append), silver (incremental merge, cast, latest row per key). Run 1 = full load, run 2 = delta only. Covers `is_incremental()`, `unique_key`, `--full-refresh` and late-arriving data | 75 min |
| 4 | dbt gold, tests and contracts | `dim_customer`, `dim_product`, `fct_sales` with enforced contracts, plus unique / not_null / relationships / accepted_values tests. What contracts do NOT catch | 60 min |
| 5 | DEV to PROD | Targets `dev` / `prod` that pick the database; deploy the same project to PROD | 30 min |
| 6 | Data quality with DMFs | Comparison table (COPY validation vs tests vs contracts vs DMFs); DMFs with expectations on silver tables (nulls, duplicates, row count, freshness, `unit_price > 0`); keeping DMFs attached after dbt runs, including `--full-refresh` | 45 min |
| 7 | Semantic view | `dbt_semantic_view` package: semantic view in `SEMANTIC` with facts, dimensions, metrics, synonyms and verified queries | 45 min |
| 8 | Cortex Agent | Agent with a Cortex Analyst tool, agent instructions, a read-only `SPORTSHOP_ANALYST` role, and 8 test questions with expected answers | 45 min |
| 9 | Failure lab | Scenarios A–E (inject, observe, diagnose, fix, rerun, verify), quarantine table, and a gate that stops bad data before PROD | 90 min |
| 10 | Cleanup and cost | Cleanup script; tips on XS warehouse, auto-suspend, suspended Tasks and DMF schedules; next steps (CI/CD, SCD2, Cortex Search, Snowpipe/Streaming) | 15 min |

**Total: about 8.5 hours**, which fits a 2-day workshop.

---

## 2. Architecture

```
 ┌───────────────────────────────┐
 │ GENERATE_BATCH('initial' ...) │  Snowpark Python stored procedure
 └──────────────┬────────────────┘
                │ CSV files with headers
                ▼
 @RAW.SHOP_STAGE/<table>/<YYYY-MM-DD>/<table>_<nnn>.csv     (internal stage)
                │ COPY INTO ... MATCH_BY_COLUMN_NAME
                │ (run manually, then by TASK_LOAD_RAW; ON_ERROR; COPY_HISTORY)
                ▼
 RAW      customers / products / orders / order_items
          all VARCHAR + _source_file, _file_row_number, _loaded_at  (append-only)
                │ dbt (Workspaces), target dev → SPORTSHOP_DEV, prod → SPORTSHOP_PROD
                ▼
 BRONZE   brz_*   incremental append, 1:1 copy of RAW
                ▼
 SILVER   slv_*   incremental merge: cast, clean, latest row per key
                  ◄── DMFs + expectations (nulls, dups, row count, freshness, unit_price > 0)
                  ──► SILVER.quarantine_* (rows that fail the rules)
                ▼
 GOLD     dim_customer, dim_product, fct_sales
          enforced contracts + dbt tests
                ▼
 SEMANTIC sv_sportshop   (dbt_semantic_view package)
                ▼
 Cortex Agent  SPORTSHOP_AGENT ── Cortex Analyst tool ── role SPORTSHOP_ANALYST (read-only)
                ▼
 Shop owner asks questions in plain language
```

**Quality layers, in order:** COPY (file format) → dbt tests (values and relationships) → contracts (shape and types) → DMFs (monitoring on silver).

---

## 3. Repo structure

```
sportshop/
├── setup/
│   ├── 00_setup.sql              roles, warehouse, databases, schemas, stage, file format
│   ├── 01_generate_batch.sql     Snowpark procedure (Python inline)
│   ├── 02_raw_tables.sql
│   ├── 03_copy_into.sql
│   ├── 04_task.sql
│   ├── 06_dmfs.sql
│   ├── 08_agent.sql
│   └── 99_cleanup.sql
└── dbt_sportshop/                dbt Project (Workspaces)
    ├── dbt_project.yml
    ├── profiles.yml              targets: dev, prod
    ├── packages.yml              Snowflake-Labs/dbt_semantic_view
    ├── macros/
    │   ├── generate_schema_name.sql    use BRONZE/SILVER/GOLD exactly, no prefix
    │   └── apply_dmfs.sql              post-hook that re-attaches DMFs
    ├── models/
    │   ├── sources.yml
    │   ├── bronze/  brz_customers.sql, brz_products.sql, brz_orders.sql, brz_order_items.sql, _bronze.yml
    │   ├── silver/  slv_customers.sql, slv_products.sql, slv_orders.sql, slv_order_items.sql, _silver.yml
    │   ├── gold/    dim_customer.sql, dim_product.sql, fct_sales.sql, _gold.yml (contracts + tests)
    │   └── semantic/ sv_sportshop.sql, _semantic.yml
    └── tests/       assert_no_quarantine_rows.sql (gate before PROD)
```

---

## 4. Sample data (hard-coded, the same for everyone)

- **Files:** `@RAW.SHOP_STAGE/<table>/<batch_date>/<table>_<nnn>.csv`
- **Timestamps:** `YYYY-MM-DD HH24:MI:SS`
- **Order statuses allowed:** `pending`, `completed`, `cancelled`

### Batch `initial` (folder `2026-01-31`, files `_001`)

**customers**
| customer_id | first_name | last_name | email | city | updated_at |
|---|---|---|---|---|---|
| C001 | Anna | Berg | anna.berg@example.com | Oslo | 2026-01-01 08:00:00 |
| C002 | Ben | Carter | ben.carter@example.com | Bergen | 2026-01-01 08:00:00 |
| C003 | Clara | Diaz | clara.diaz@example.com | Oslo | 2026-01-01 08:00:00 |
| C004 | David | Evans | david.evans@example.com | Trondheim | 2026-01-01 08:00:00 |

**products**
| product_id | product_name | category | list_price | updated_at |
|---|---|---|---|---|
| P001 | Running Shoes | Footwear | 120.00 | 2026-01-01 08:00:00 |
| P002 | Football | Equipment | 30.00 | 2026-01-01 08:00:00 |
| P003 | Yoga Mat | Fitness | 25.00 | 2026-01-01 08:00:00 |
| P004 | Tennis Racket | Equipment | 150.00 | 2026-01-01 08:00:00 |
| P005 | Water Bottle | Accessories | 10.00 | 2026-01-01 08:00:00 |

**orders**
| order_id | customer_id | order_date | status | updated_at |
|---|---|---|---|---|
| O1001 | C001 | 2026-01-05 | completed | 2026-01-05 10:00:00 |
| O1002 | C002 | 2026-01-10 | completed | 2026-01-10 11:00:00 |
| O1003 | C003 | 2026-01-15 | pending | 2026-01-15 12:00:00 |
| O1004 | C001 | 2026-01-20 | completed | 2026-01-20 13:00:00 |
| O1005 | C004 | 2026-01-25 | cancelled | 2026-01-25 14:00:00 |

**order_items**
| order_item_id | order_id | product_id | quantity | unit_price | updated_at |
|---|---|---|---|---|---|
| OI0001 | O1001 | P001 | 1 | 120.00 | 2026-01-05 10:00:00 |
| OI0002 | O1002 | P002 | 2 | 30.00 | 2026-01-10 11:00:00 |
| OI0003 | O1003 | P003 | 1 | 25.00 | 2026-01-15 12:00:00 |
| OI0004 | O1004 | P004 | 1 | 150.00 | 2026-01-20 13:00:00 |
| OI0005 | O1005 | P001 | 1 | 120.00 | 2026-01-25 14:00:00 |

**Checkpoint after `initial`:** revenue = 120 + 60 + 150 = **330.00**

### Batch `delta` (folder `2026-02-15`, files `_002`)

**customers:** 1 new row, 1 updated row
| customer_id | first_name | last_name | email | city | updated_at |
|---|---|---|---|---|---|
| C005 | Emma | Fischer | emma.fischer@example.com | Stavanger | 2026-02-01 09:00:00 |
| C002 | Ben | Carter | **ben.c@example.com** | Bergen | 2026-02-01 09:30:00 |

**products:** 1 new row, 1 updated row
| product_id | product_name | category | list_price | updated_at |
|---|---|---|---|---|
| P006 | Cycling Helmet | Equipment | 80.00 | 2026-02-01 09:00:00 |
| P003 | Yoga Mat | Fitness | **28.00** | 2026-02-01 09:30:00 |

The P003 price change teaches a point: revenue uses `order_items.unit_price`, so the old O1003 line stays at 25.00.

**orders:** 1 status change, 3 new rows
| order_id | customer_id | order_date | status | updated_at |
|---|---|---|---|---|
| O1003 | C003 | 2026-01-15 | **completed** | 2026-02-02 08:00:00 |
| O1006 | C005 | 2026-02-03 | completed | 2026-02-03 10:00:00 |
| O1007 | C002 | 2026-02-10 | completed | 2026-02-10 15:00:00 |
| O1008 | C003 | 2026-02-14 | pending | 2026-02-14 16:00:00 |

**order_items**
| order_item_id | order_id | product_id | quantity | unit_price | updated_at |
|---|---|---|---|---|---|
| OI0006 | O1006 | P006 | 1 | 80.00 | 2026-02-03 10:00:00 |
| OI0007 | O1006 | P005 | 4 | 10.00 | 2026-02-03 10:00:00 |
| OI0008 | O1007 | P001 | 2 | 120.00 | 2026-02-10 15:00:00 |
| OI0009 | O1008 | P003 | 1 | 28.00 | 2026-02-14 16:00:00 |

**Row counts in RAW after `initial` + `delta`:** customers 6, products 7, orders 9, order_items 9.
**Row counts in silver:** 5 customers, 6 products, 8 orders, 9 order_items.

### Expected answers on clean data (initial + delta)

These are the answers the agent should give:

- **Total revenue:** **715.00**
- **By month:** Jan 2026 = **355.00** (O1001 120, O1002 60, O1003 25, O1004 150); Feb 2026 = **360.00** (O1006 120, O1007 240)
- **By category:** Footwear **360**, Equipment **290**, Accessories **40**, Fitness **25**
- **Best customers:** Ben Carter **300**, Anna Berg **270**, Emma Fischer **120**, Clara Diaz **25**, David Evans **0** (his only order was cancelled)
- **Top item by units:** Water Bottle, **4** units
- **Top item by revenue:** Running Shoes, **360**. Units and revenue give different winners on purpose.
- **Completed orders:** **6**. Average order value = 715 / 6 = **119.17**

### Broken batches

Each broken batch uses its own folder so that errors do not hide each other.

**`broken_a`** (folder `2026-03-01`, `orders/orders_broken_a.csv`): unclosed quote.
```
order_id,customer_id,order_date,status,updated_at
O1009,C001,2026-03-01,"completed,2026-03-01 09:00:00
```
Caught at `COPY INTO`.

**`broken_b`** (folder `2026-03-02`): the source renames `unit_price` to `price`.
- orders: `O1009,C004,2026-03-02,completed,2026-03-02 10:00:00`
- order_items header is `order_item_id,order_id,product_id,quantity,price,updated_at`
- order_items row: `OI0010,O1009,P002,1,30.00,2026-03-02 10:00:00`

`MATCH_BY_COLUMN_NAME` loads `unit_price` as NULL. The dbt `not_null` test catches it.

**Scenario C:** code change only, no batch. A developer removes the `quantity` cast in `fct_sales`, or renames `unit_price` to `price`. The enforced contract fails the build.

**`broken_d`** (folder `2026-03-03`)
- orders: `O1010,C001,2026-03-03,shipped,2026-03-03 11:00:00`. `shipped` is not an allowed status, so `accepted_values` fails.
- order_items: `OI0011,O9999,P001,1,120.00,2026-03-03 11:00:00`. Order O9999 does not exist, so `relationships` fails.

**`broken_e`** (folder `2026-03-04`). No dbt tests cover these two problems, so the DMFs are what catch them.
- customers: `C006,Frank,Green,,Bergen,2026-03-04 09:00:00` (empty email, cast to NULL in silver)
- orders: `O1011,C005,2026-03-04,completed,2026-03-04 12:00:00`
- order_items: `OI0012,O1011,P005,1,-10.00,2026-03-04 12:00:00` (negative price)

The DMF expectations `NULL_COUNT(email) = 0` and `unit_price > 0` fail. The rows are moved to quarantine, and the PROD gate blocks the deploy.

The failure lab ends with a "restore clean state" step, so the agent questions always return the 715.00 answers.

---

## 5. Features I will check in the docs while writing

These are the points I have to confirm before I can rely on them. I won't write syntax for them until I've checked the current docs.

- **DMFs and DMF expectations:** DMFs need Enterprise edition or higher. Expectations are a newer feature. If your account doesn't have them, the workaround is dbt tests plus a scheduled check query.
- **DMFs after `--full-refresh`:** a full refresh recreates the table and drops the DMF links. My plan is a `post_hook` macro that re-attaches them.
- **dbt Projects on Snowflake:** `dbt deps` needs an external access integration for `packages.yml`. I also need to confirm how `--target` works with deploy and execute.
- **`dbt_semantic_view` package:** current version and its materialization syntax.
- **Cortex Agents and Cortex Analyst:** whether they are available in your region, and whether cross-region inference has to be turned on.
- **Trial accounts:** limits on Cortex credits and external access.

---

## 6. Questions for you

1. **Edition and region:** Enterprise or trial, and which cloud and region? This decides the DMF and Cortex sections.
2. **Privileges:** Can learners use `ACCOUNTADMIN` for setup, or should the workbook build a `SPORTSHOP_ADMIN` role with only the grants it needs?
3. **Order of modules:** I placed the failure lab after the agent and finish it with a "restore clean state" step. Would you rather have the failure lab before the agent?
4. **Workspace:** Will the dbt project live in a Git-connected Workspace or a plain Workspace? Git is out of scope, but it changes the deploy steps.
5. **Currency and names:** Is a generic currency (no symbol) fine, along with `COMPUTE_WH_XS` as the warehouse name and the product column name `list_price`?
