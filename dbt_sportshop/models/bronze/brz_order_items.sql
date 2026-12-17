-- Bronze: 1:1 copy of RAW.ORDER_ITEMS. Append only the rows loaded since the last run.
{{ config(incremental_strategy='append') }}

select *
from {{ source('raw', 'order_items') }}

{% if is_incremental() %}
where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
