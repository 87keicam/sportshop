-- Silver: typed, cleaned, one row per product_id (latest updated_at wins).
{{ config(incremental_strategy='merge', unique_key='product_id') }}

with new_rows as (
    select * from {{ ref('brz_products') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(product_id))                                    as product_id,
        trim(product_name)                                         as product_name,
        trim(category)                                             as category,
        try_to_number(list_price, 10, 2)                           as list_price,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by product_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
left join {{ this }} t on t.product_id = l.product_id
where t.product_id is null or l.updated_at > t.updated_at
{% endif %}
