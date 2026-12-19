-- Module 2: manual COPY INTO, idempotency, COPY_HISTORY.
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE COMPUTE_WH_XS;
USE SCHEMA SPORTSHOP_DEV.RAW;

-- 1. Manual load of one table
COPY INTO ORDERS
  FROM @SHOP_STAGE/orders/
  FILE_FORMAT = (FORMAT_NAME = 'CSV_FF')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE          -- header names -> table columns
  INCLUDE_METADATA = (
    _source_file     = METADATA$FILENAME,
    _file_row_number = METADATA$FILE_ROW_NUMBER,
    _loaded_at       = METADATA$START_SCAN_TIME)
  ON_ERROR = ABORT_STATEMENT;                      -- any bad row fails the whole statement

-- 2. Idempotency: run the exact same statement again -> "Copy executed with 0 files processed."
COPY INTO ORDERS
  FROM @SHOP_STAGE/orders/
  FILE_FORMAT = (FORMAT_NAME = 'CSV_FF')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
  INCLUDE_METADATA = (
    _source_file     = METADATA$FILENAME,
    _file_row_number = METADATA$FILE_ROW_NUMBER,
    _loaded_at       = METADATA$START_SCAN_TIME)
  ON_ERROR = ABORT_STATEMENT;

-- 3. Load the other tables the same way, via one procedure (also used by the Task)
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
-- customers=1 file(s) products=1 file(s) orders=0 file(s) order_items=1 file(s)

-- 4. What was loaded, and when?
SELECT table_name, file_name, status, row_count, row_parsed, first_error_message, last_load_time
FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
  TABLE_NAME => 'SPORTSHOP_DEV.RAW.ORDERS',
  START_TIME => DATEADD('hour', -24, CURRENT_TIMESTAMP())))
ORDER BY last_load_time;
