-- Bronze: 1:1 copy of RAW.PRODUCTS. Append only the rows loaded since the last run.
{{ config(incremental_strategy='append') }}

select *
from {{ source('raw', 'products') }}

{% if is_incremental() %}
where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
