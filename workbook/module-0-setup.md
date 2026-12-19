# Module 0 – Setup (30 min)

## Goal
Create the warehouse, the two databases with five schemas each, the landing stage, the CSV file format, and a Git-connected Workspace for the dbt project.

## Why it matters
Every later module uses these names, so we create them once and never rename them. Two databases with identical schemas let the same dbt code build DEV or PROD just by switching target. An XS warehouse that auto-suspends keeps the workshop cheap. Git gives the dbt project version history and a safe place to experiment.

> **Workshop shortcut:** we use `ACCOUNTADMIN`, as agreed. In a real project you would create a dedicated admin role with only the grants it needs. Module 8 still creates a read-only role for business users.

## Step 1 – Warehouse, databases, schemas
File: `sportshop/setup/00_setup.sql`

```sql
USE ROLE ACCOUNTADMIN;

-- 1. Warehouse: smallest size, suspends after 60 s idle
CREATE WAREHOUSE IF NOT EXISTS COMPUTE_WH_XS
  WAREHOUSE_SIZE      = 'XSMALL'
  AUTO_SUSPEND        = 60
  AUTO_RESUME         = TRUE
  INITIALLY_SUSPENDED = TRUE
  COMMENT = 'Sportshop workshop';
USE WAREHOUSE COMPUTE_WH_XS;

-- 2. Databases (DEV and PROD) + admin DB for integrations/secrets
CREATE DATABASE IF NOT EXISTS SPORTSHOP_DEV;
CREATE DATABASE IF NOT EXISTS SPORTSHOP_PROD;
CREATE DATABASE IF NOT EXISTS SPORTSHOP_ADMIN;
CREATE SCHEMA  IF NOT EXISTS SPORTSHOP_ADMIN.INTEGRATIONS;

-- 3. The same five schemas in both databases
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_DEV.RAW;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_DEV.BRONZE;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_DEV.SILVER;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_DEV.GOLD;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_DEV.SEMANTIC;

CREATE SCHEMA IF NOT EXISTS SPORTSHOP_PROD.RAW;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_PROD.BRONZE;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_PROD.SILVER;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_PROD.GOLD;
CREATE SCHEMA IF NOT EXISTS SPORTSHOP_PROD.SEMANTIC;
```

## Step 2 – File format and landing stage (in both databases)
Add this to the same file:

```sql
-- CSV with header; PARSE_HEADER is required for MATCH_BY_COLUMN_NAME in Module 2
CREATE FILE FORMAT IF NOT EXISTS SPORTSHOP_DEV.RAW.CSV_FF
  TYPE = CSV
  PARSE_HEADER = TRUE
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  EMPTY_FIELD_AS_NULL = TRUE
  TRIM_SPACE = TRUE;

CREATE FILE FORMAT IF NOT EXISTS SPORTSHOP_PROD.RAW.CSV_FF
  TYPE = CSV
  PARSE_HEADER = TRUE
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  EMPTY_FIELD_AS_NULL = TRUE
  TRIM_SPACE = TRUE;

-- Internal stage where the simulator drops files: /<table>/<YYYY-MM-DD>/<file>.csv
CREATE STAGE IF NOT EXISTS SPORTSHOP_DEV.RAW.SHOP_STAGE
  DIRECTORY  = (ENABLE = TRUE)
  ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE')
  COMMENT = 'Landing zone for the shop sales system';

CREATE STAGE IF NOT EXISTS SPORTSHOP_PROD.RAW.SHOP_STAGE
  DIRECTORY  = (ENABLE = TRUE)
  ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE')
  COMMENT = 'Landing zone for the shop sales system';
```

## Step 3 – Prepare GitHub
1. In GitHub, create an **empty private repository** named `sportshop`. You don't need a README.
2. Create a **fine-grained personal access token**: GitHub → Settings → Developer settings → Fine-grained tokens.
   - **Repository access:** only `sportshop`
   - **Permissions:** Contents = Read and write
3. Copy the token. You'll paste it once in Step 4 and then never again.

## Step 4 – Git API integration and secret
File: `sportshop/setup/00_setup.sql`. Replace `<github_user>` and `<token>` with your own values.

```sql
USE ROLE ACCOUNTADMIN;

-- Secret holding the GitHub token (never commit this file with the token filled in)
CREATE OR REPLACE SECRET SPORTSHOP_ADMIN.INTEGRATIONS.GITHUB_PAT
  TYPE     = PASSWORD
  USERNAME = '<github_user>'
  PASSWORD = '<token>';

-- Lets Snowflake talk to your GitHub account over HTTPS
CREATE OR REPLACE API INTEGRATION SPORTSHOP_GIT_API
  API_PROVIDER = git_https_api
  API_ALLOWED_PREFIXES = ('https://github.com/<github_user>')
  ALLOWED_AUTHENTICATION_SECRETS = (SPORTSHOP_ADMIN.INTEGRATIONS.GITHUB_PAT)
  ENABLED = TRUE;
```

## Step 5 – External access for `dbt deps`
We need this in Module 7 to install the `dbt_semantic_view` package.

> **Trial accounts:** this step fails with *"External access is not supported for trial accounts."* Skip it, and add `dbt_semantic_view` as a local package in `dbt_sportshop/local_packages/` instead (download it from https://github.com/Snowflake-Labs/dbt_semantic_view). See [troubleshooting](troubleshooting.md).

```sql
CREATE OR REPLACE NETWORK RULE SPORTSHOP_ADMIN.INTEGRATIONS.DBT_DEPS_RULE
  MODE = EGRESS
  TYPE = HOST_PORT
  VALUE_LIST = ('hub.getdbt.com', 'codeload.github.com');

CREATE OR REPLACE EXTERNAL ACCESS INTEGRATION SPORTSHOP_DBT_DEPS_EAI
  ALLOWED_NETWORK_RULES = (SPORTSHOP_ADMIN.INTEGRATIONS.DBT_DEPS_RULE)
  ENABLED = TRUE;
```

## Step 6 – Create the Git-connected Workspace (Snowsight UI)
This step can only be done in the UI. There is no SQL command for it.

1. Go to **Projects » Workspaces**, open the workspace selector and choose **From Git repository**.
2. Fill in the form:
   - **Repository URL:** `https://github.com/<github_user>/sportshop.git`
   - **Workspace name:** `sportshop`
   - **API integration:** `SPORTSHOP_GIT_API`
   - **Authentication:** Personal access token, then select the secret `SPORTSHOP_ADMIN.INTEGRATIONS.GITHUB_PAT`
3. In the new workspace, create the folders `setup/` and `dbt_sportshop/`, and save this module's SQL as `setup/00_setup.sql` (with the token replaced by `<token>` again).
4. Open **Changes**, write the commit message `Module 0: setup`, then **Commit** and **Push**.

> A Git-connected Workspace is private to you and can't be shared with grants. Teammates each connect their own Workspace to the same repo and share work through push and pull.

## Expected output
- Each `CREATE` returns `... successfully created.`
- In GitHub, the `sportshop` repo shows `setup/00_setup.sql` in a commit named "Module 0: setup".

## Checkpoint query
```sql
SELECT catalog_name, schema_name
FROM SPORTSHOP_DEV.INFORMATION_SCHEMA.SCHEMATA
WHERE schema_name IN ('RAW','BRONZE','SILVER','GOLD','SEMANTIC')
UNION ALL
SELECT catalog_name, schema_name
FROM SPORTSHOP_PROD.INFORMATION_SCHEMA.SCHEMATA
WHERE schema_name IN ('RAW','BRONZE','SILVER','GOLD','SEMANTIC')
ORDER BY 1, 2;
-- Expect 10 rows (5 per database)

SHOW INTEGRATIONS LIKE 'SPORTSHOP%';
-- Expect SPORTSHOP_GIT_API and SPORTSHOP_DBT_DEPS_EAI, both enabled = true
```

## Common mistakes

| Symptom | Cause | Fix |
|---|---|---|
| The Workspace can't reach the repo | `API_ALLOWED_PREFIXES` doesn't match the repo URL | Use `https://github.com/<github_user>`, which is case-sensitive |
| Authentication fails | The token has no access to the repo, or has expired | Regenerate it with Contents = Read and write on `sportshop` |
| The token shows up in GitHub | It was committed in `00_setup.sql` | Revoke the token at once, create a new one, and keep `<token>` as a placeholder in the file |
| `PARSE_HEADER` error later in COPY | A file format without `PARSE_HEADER = TRUE` | Recreate `CSV_FF` exactly as in Step 2 |
| Credits keep running | `AUTO_SUSPEND` was not set | `ALTER WAREHOUSE COMPUTE_WH_XS SET AUTO_SUSPEND = 60;` |

## Exercise
Write one query that proves the warehouse is XS and auto-suspends after 60 seconds.

<details><summary>Solution</summary>

```sql
SHOW WAREHOUSES LIKE 'COMPUTE_WH_XS';
SELECT "name", "size", "auto_suspend", "auto_resume"
FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
-- COMPUTE_WH_XS | X-Small | 60 | true
```
</details>
