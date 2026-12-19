-- Module 2: RAW tables. Append-only, all business columns VARCHAR, plus load metadata.
-- Run once per database (SPORTSHOP_DEV now, SPORTSHOP_PROD in Module 5).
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
