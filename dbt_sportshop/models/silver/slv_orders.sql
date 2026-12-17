-- Silver: typed, cleaned, one row per order_id (latest updated_at wins, e.g. pending -> completed).
{{ config(incremental_strategy='merge', unique_key='order_id') }}

with new_rows as (
    select * from {{ ref('brz_orders') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(order_id))                                      as order_id,
        upper(trim(customer_id))                                   as customer_id,
        try_to_date(order_date, 'YYYY-MM-DD')                      as order_date,
        lower(trim(status))                                        as status,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by order_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
left join {{ this }} t on t.order_id = l.order_id
where t.order_id is null or l.updated_at > t.updated_at
{% endif %}
