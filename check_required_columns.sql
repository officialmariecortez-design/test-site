-- Run this in the Supabase SQL Editor and share the results.
-- It lists every column that MUST be provided on insert
-- (not null, no default) for the three tables the
-- "create shipment" flow writes to.

select table_name, column_name, data_type, is_nullable, column_default
from information_schema.columns
where table_schema = 'public'
  and table_name in ('orders', 'shipments', 'tracking_events')
  and is_nullable = 'NO'
  and column_default is null
order by table_name, ordinal_position;
