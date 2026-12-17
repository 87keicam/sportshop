-- Silver: typed, cleaned, one row per customer_id (latest updated_at wins).
{{ config(incremental_strategy='merge', unique_key='customer_id') }}

with new_rows as (
    select * from {{ ref('brz_customers') }}
    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}
),

cleaned as (
    select
        upper(trim(customer_id))                                   as customer_id,
        trim(first_name)                                           as first_name,
        trim(last_name)                                            as last_name,
        nullif(lower(trim(email)), '')                             as email,
        trim(city)                                                 as city,
        try_to_timestamp_ntz(updated_at, 'YYYY-MM-DD HH24:MI:SS')  as updated_at,
        _source_file,
        _loaded_at
    from new_rows
),

latest as (
    select * from cleaned
    qualify row_number() over (partition by customer_id order by updated_at desc, _loaded_at desc) = 1
)

select l.*
from latest l
{% if is_incremental() %}
-- Late-arriving data: never let an older version overwrite a newer one
left join {{ this }} t on t.customer_id = l.customer_id
where t.customer_id is null or l.updated_at > t.updated_at
{% endif %}
