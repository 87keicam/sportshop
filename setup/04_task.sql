-- Module 2: automate loading with a scheduled Task. Suspend it at the end of the module.
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH_XS;
USE SCHEMA SPORTSHOP_DEV.RAW;

CREATE OR REPLACE TASK TASK_LOAD_RAW
  WAREHOUSE = COMPUTE_WH_XS
  SCHEDULE  = '10 MINUTE'
  COMMENT   = 'Loads new files from RAW.SHOP_STAGE into RAW tables'
AS
  CALL LOAD_RAW();

-- Tasks are created suspended. RESUME starts the schedule.
ALTER TASK TASK_LOAD_RAW RESUME;

-- Don't wait 10 minutes: trigger one run now
EXECUTE TASK TASK_LOAD_RAW;

-- Check the runs (state: SCHEDULED -> EXECUTING -> SUCCEEDED / FAILED)
SELECT name, state, error_message, scheduled_time, completed_time
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME => 'TASK_LOAD_RAW'))
ORDER BY scheduled_time DESC
LIMIT 5;

-- End of module: stop the schedule (no more warehouse wake-ups)
ALTER TASK TASK_LOAD_RAW SUSPEND;
SHOW TASKS LIKE 'TASK_LOAD_RAW';   -- state = suspended
