# Sports Shop Pipeline Workbook

A hands-on workshop for junior data engineers. You build an end-to-end pipeline on Snowflake: source simulator → ingestion → dbt (bronze / silver / gold) → semantic view → Cortex Agent.

| # | Module | File |
|---|---|---|
| – | Plan, architecture and sample data | [00-plan.md](00-plan.md) |
| 0 | Setup | [module-0-setup.md](module-0-setup.md) |
| 1 | Source simulator | [module-1-source-simulator.md](module-1-source-simulator.md) |
| 2 | Ingestion | [module-2-ingestion.md](module-2-ingestion.md) |
| 3 | dbt bronze and silver | [module-3-dbt-bronze-silver.md](module-3-dbt-bronze-silver.md) |
| 4–9 | Gold & tests, DEV→PROD, DMFs, semantic view, Cortex Agent, failure lab | Coming next |
| – | Troubleshooting and FAQ | [troubleshooting.md](troubleshooting.md) |

The SQL scripts live in [`../setup`](../setup) and the dbt project in [`../dbt_sportshop`](../dbt_sportshop).
