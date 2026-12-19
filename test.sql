CALL SPORTSHOP_DEV.RAW.GENERATE_BATCH('delta');
CALL SPORTSHOP_DEV.RAW.LOAD_RAW();
-- expect: customers=1 file(s) products=1 file(s) orders=1 file(s) order_items=1 file(s)