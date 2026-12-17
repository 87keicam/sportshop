-- Silver: typed, cleaned, one row per order_item_id (latest updated_at wins).
{{ config(incremental_strategy='merge', unique_key='order_item_id') }}

with new_rows as (
    select * from {{ ref('brz_order_items') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(order_item_id))                                 as order_item_id,
        upper(trim(order_id))                                      as order_id,
        upper(trim(product_id))                                    as product_id,
        try_to_number(quantity, 10, 0)                             as quantity,
        try_to_number(unit_price, 10, 2)                           as unit_price,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by order_item_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
left join {{ this }} t on t.order_item_id = l.order_item_id
where t.order_item_id is null or l.updated_at > t.updated_at
{% endif %}
