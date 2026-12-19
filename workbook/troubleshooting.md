# Troubleshooting and FAQ

Fixes and answers collected while working through Modules 0–3.

## Module 0: Step 2 / Step 5 on a trial account

**What was wrong**
- **Step 2 is fine.** Both `CSV_FF` file formats and both `SHOP_STAGE` stages exist in DEV and PROD. The Git API integration `SPORTSHOP_GIT_API` is in place too.
- **Step 5 is what failed:** *"External access is not supported for trial accounts."* That makes the second checkpoint query show only `SPORTSHOP_GIT_API`. Your account is Enterprise, but it's still a trial.
- **Workaround:** we skip `dbt deps` from the internet and add the `dbt_semantic_view` package to the repo ourselves as a local package. Module 7 uses this approach, and `setup/00_setup.sql` has Step 5 commented out.
- While testing, I created the network rule `SPORTSHOP_ADMIN.INTEGRATIONS.DBT_DEPS_RULE`. It does nothing without the integration; the cleanup script will drop it.

**Why I couldn't push**
- GitHub isn't connected to this session.
- This sandbox has no internet access.
- A Git-connected Workspace can't be written to by SQL or CLI. Yours doesn't appear in `SHOW WORKSPACES` either, so I couldn't find it.

**Files written**
- `My Workspace → sportshop/setup/00_setup.sql`
- `My Workspace → sportshop/README.md`
- `My Workspace → sportshop/.gitignore`
- `My Workspace → sportshop/dbt_sportshop/local_packages/.gitkeep`

**To get them into GitHub (2 minutes)**
1. Open your Git-connected `sportshop` Workspace and create the same folders.
2. Copy the contents of each file into it.
3. Under **Changes**, commit with the message "Module 0: setup", then **Push**.

**One thing only you can do:** download the package ZIP from `https://github.com/Snowflake-Labs/dbt_semantic_view`. Upload its contents to `dbt_sportshop/local_packages/dbt_semantic_view/` in the Git Workspace, then commit and push.

If you connect GitHub to this session, I can push the files for later modules straight to the repo. Next is **Module 1 – Source simulator**. Shall I write it?

## Do I need `CREATE GIT REPOSITORY`?

No, you don't need it. That command creates a different feature from what you've set up.

| | Git-connected Workspace (what you have) | `GIT REPOSITORY` object (that command) |
|---|---|---|
| What it is | An editor connected to your repo | A read-only copy of the repo inside Snowflake |
| Can commit and push | Yes | No, it only fetches |
| Used for | Writing and running the dbt project (this workshop) | Running files straight from Git (`EXECUTE IMMEDIATE FROM`), or deploying from Git in CI/CD |

The workshop deploys to PROD from the Workspace in Module 5, so it never needs this object.

If you want to try it as an extra, here it is with our names. Your setup has no `github_pat_int` or `admin_db`; they're `SPORTSHOP_GIT_API` and `SPORTSHOP_ADMIN.INTEGRATIONS.GITHUB_PAT`.

```sql
CREATE OR REPLACE GIT REPOSITORY SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO
  API_INTEGRATION = SPORTSHOP_GIT_API
  GIT_CREDENTIALS = SPORTSHOP_ADMIN.INTEGRATIONS.GITHUB_PAT
  ORIGIN = 'https://github.com/<github_user>/sportshop.git';

ALTER GIT REPOSITORY SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO FETCH;   -- pull latest commits
SHOW GIT BRANCHES IN GIT REPOSITORY SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO;
LS @SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO/branches/main/setup/;

-- Example: rebuild the RAW tables in DEV straight from the committed file
EXECUTE IMMEDIATE FROM @SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO/branches/main/setup/02_raw_tables.sql;
```

Two things to know before you try it:
- It only sees what you've **pushed**. Run `FETCH` after each push.
- The example works because `02_raw_tables.sql` uses `CREATE TABLE IF NOT EXISTS`, so it changes nothing. Don't run files that recreate tables, such as `01_generate_batch.sql` with `CREATE OR REPLACE`, unless you mean to.

## `File ... not found in stage` when running from the repo

Your repo setup works. The file isn't there because GitHub only has one file on `main`, `test.sql`: the workshop files haven't been pushed yet, or were pushed to another branch. Only one branch, `main`, exists in the repo.

To fix it:

1. **Open your Git-connected Workspace** and check that `setup/02_raw_tables.sql` and the other files exist there. If they don't, copy them in from `My Workspace → sportshop/`, keeping the same folders (`setup/…`, `dbt_sportshop/…`).
2. **Open Changes**, select all files, commit, and click **Push**. Committing alone isn't enough; the push is what sends the files to GitHub.
3. **Fetch and check again:**
   ```sql
   ALTER GIT REPOSITORY SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO FETCH;
   LS @SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO/branches/main/setup/;
   ```
   You should see `00_setup.sql` through `04_task.sql`. Then the `EXECUTE IMMEDIATE FROM` command will work.

If `LS` still shows only `test.sql` after the push, run `LS @SPORTSHOP_ADMIN.INTEGRATIONS.SPORTSHOP_REPO/branches/main/;` and paste the output. If the paths start with a folder such as `sportshop/setup/…`, add that folder to the path in your command.

## Where do I create the project files: Git or Snowflake?

Create them in **Snowflake**, in your Git-connected Workspace. Don't create them on github.com. The Workspace is where you edit and run dbt, and you push from it to GitHub. GitHub only stores the copy.

```
Snowsight Workspace (edit + run dbt)  --Push-->  GitHub (stores history)  --FETCH-->  SPORTSHOP_REPO (read-only)
```

**Steps:**
1. In Snowsight, go to **Projects » Workspaces** and open the workspace you connected to GitHub (the one that shows `test.sql`).
2. Create the folders and files with the **+** button in the file panel:
   ```
   setup/
     00_setup.sql ... 04_task.sql
   dbt_sportshop/
     dbt_project.yml
     profiles.yml
     macros/generate_schema_name.sql
     models/sources.yml
     models/bronze/  (5 files)
     models/silver/  (5 files)
   ```
3. Paste each file's content from the module, or copy it from your **My Workspace**, where I saved everything under `sportshop/`.
4. Open **Changes**, write a message, then **Commit** and **Push**.

Once `dbt_project.yml` is in `dbt_sportshop/`, the Workspace recognises it as a dbt project. The toolbar then shows the project, target (`dev` or `prod`) and command (`Run`, `Compile` and so on) that Module 3 Step 4 uses.

**Tip:** create the files in the Git Workspace directly and don't run dbt from My Workspace. That way there's only one copy that you edit and push.

## I can't find Projects » Workspaces

The docs still say **Projects » Workspaces**, but they also mention that Snowflake has been regrouping the Snowsight menu, so your menu may not match. Two likely reasons you don't see it:

1. **You're in CoCo mode.** CoCo mode replaces the normal menu with your list of chat sessions. At the top of the sidebar, click **Home** (the **Home | CoCo** toggle) to get the normal Snowsight menu back.
2. **Your menu uses the new layout.** Look for **Workspaces** as a menu item of its own, or under a group such as **Projects** or **Develop**.

If neither works, there's a direct way in: open any worksheet or file in Snowsight. The editor that opens is a Workspace, and at the top of its file panel there's a workspace selector. Your Git-connected workspace should be listed there next to **My Workspace**.

Your Git workspace definitely exists: `LS` on the repo showed the `test.sql` you pushed from it.

## Git workspace vs GitHub repo vs `SPORTSHOP_REPO`

Not quite. There are three separate things with similar names:

| Thing | Where it lives | What you do with it |
|---|---|---|
| **GitHub repo** `sportshop` | github.com | Stores the files and their history |
| **Git workspace** | Snowsight (an editor) | **Edit files and run dbt here**, then push to the repo |
| **`SPORTSHOP_REPO`** | A Snowflake object (the `CREATE GIT REPOSITORY` you ran) | A read-only copy of the repo; you can only `FETCH` and `LS` it |

The Git workspace is a **copy of the repo that you can edit** inside Snowsight. When you push, your changes go to the GitHub repo.

**How was `test.sql` created?**
- **On github.com:** then you may not have a Git workspace yet. Create one in the Workspaces editor: open the workspace selector at the top of the file panel, choose **From Git repository**, and enter `https://github.com/<github_user>/sportshop.git`, `SPORTSHOP_GIT_API` and the secret `GITHUB_PAT`. That's Module 0, Step 6.
- **In Snowsight:** then the Git workspace exists. Pick it from the same workspace selector.

Either way, the workspace selector in the Workspaces editor is where you'll find or create it. Which of the two was it for you?

## Running dbt from the Git workspace

The dbt project looks good. Three things in the screenshot:

1. **`dbt_sportshop` is recognised as a dbt project.** The folder has the dbt icon, and macros, bronze, silver, sources, `dbt_project.yml` and `profiles.yml` are all there.
2. **One change isn't pushed yet.** `dbt_project.yml` is marked **M** (modified), and **Changes** has a dot. GitHub still has the older version of that file.
3. **The `setup/` folder is missing.** Only `dbt_sportshop` and `test.sql` are at the top level. The SQL files from Modules 0–2 aren't in this workspace.

**What to do now:**

**1. Commit and push:** open **Changes**, write "Module 3: bronze and silver", then **Commit** and **Push**.

**2. Add `setup/` later.** It isn't needed to run dbt, but it keeps the repo complete. Add the folder with `00_setup.sql` to `04_task.sql` whenever you have time.

**3. Run dbt (Module 3, Step 4):**
- Click any file inside `dbt_sportshop`, e.g. `brz_orders.sql`.
- In the bar at the bottom, set the project selector to **dbt_sportshop** (it showed `starter_project` before), **Profile** to **dev**, and **Environment** to None.
- Click **Run**.

You should see 8 models succeed, bronze first and then silver. Then run the row-count check from Step 4 in a worksheet:
```sql
SELECT 'brz_orders' AS model, COUNT(*) AS rows FROM SPORTSHOP_DEV.BRONZE.BRZ_ORDERS
UNION ALL SELECT 'slv_customers',   COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_CUSTOMERS
UNION ALL SELECT 'slv_products',    COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_PRODUCTS
UNION ALL SELECT 'slv_orders',      COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS
UNION ALL SELECT 'slv_order_items', COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_ORDER_ITEMS;
-- expect 5 | 4 | 5 | 5 | 5
```

This needs Module 2 to have finished in DEV, so the RAW tables must have data. You said you ran Steps 1–6, so it should be fine. If the run fails, paste the error from the **Output** tab.

## Module 3: delta run walkthrough (Step 5)

Run 1 worked: bronze and silver were built in DEV and every count matches (5 | 4 | 5 | 5 | 5).

**Next: Step 5, the delta run.**

1. In a worksheet, make the shop send new data and load it:
   ```sql
   CALL SPORTSHOP_DEV.RAW.GENERATE_BATCH('delta');
   CALL SPORTSHOP_DEV.RAW.LOAD_RAW();
   -- expect: customers=1 file(s) products=1 file(s) orders=1 file(s) order_items=1 file(s)
   ```
2. Optionally, see the incremental logic before it runs:
   - In the dbt bar, change **Run** to **Compile** and run it.
   - Open `target/compiled/sportshop/models/silver/slv_orders.sql`.
   - The `where _loaded_at > ...` filter and the `left join` now appear, because the tables already exist.
3. Back in the dbt bar, choose **Run** again.
4. Check that only the delta was processed:
   ```sql
   SELECT _source_file, COUNT(*) AS rows
   FROM SPORTSHOP_DEV.BRONZE.BRZ_ORDERS GROUP BY 1 ORDER BY 1;
   -- orders_001.csv 5 | orders_002.csv 4

   SELECT order_id, status, updated_at, _source_file
   FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS ORDER BY order_id;
   -- 8 rows, O1003 = completed (2026-02-02 08:00:00, orders_002.csv)
   ```
5. Run the checkpoint query:
   ```sql
   SELECT
     (SELECT COUNT(*) FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS)                             AS orders,          -- 8
     (SELECT COUNT(*) - COUNT(DISTINCT order_id) FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS) AS duplicate_keys,  -- 0
     (SELECT status FROM SPORTSHOP_DEV.SILVER.SLV_ORDERS WHERE order_id = 'O1003')      AS o1003_status,    -- completed
     (SELECT SUM(i.quantity * i.unit_price)
        FROM SPORTSHOP_DEV.SILVER.SLV_ORDER_ITEMS i
        JOIN SPORTSHOP_DEV.SILVER.SLV_ORDERS o USING (order_id)
       WHERE o.status = 'completed')                                                    AS revenue;         -- 715.00
   ```

Then do Step 6 (`--full-refresh`) and the exercise.

