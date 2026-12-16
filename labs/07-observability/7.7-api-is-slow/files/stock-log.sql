-- The stock log of the tax office: one row for every box that came or went, with what was left.
create table stock_log (
    id         bigint generated always as identity,
    product_id bigint      not null,
    change     integer     not null,
    balance    bigint      not null,
    at         timestamptz not null default now(),
    note       text
);

insert into stock_log (product_id, change, balance, note)
select 1 + g % 4, -1, 100000000 - g, 'till ' || g
from generate_series(1, 6000000) g;
analyze stock_log;

create function write_stock_log() returns trigger language plpgsql as $$
declare
    last bigint;
begin
    select balance into last from stock_log
    where product_id = new.product_id order by id desc limit 1;
    insert into stock_log (product_id, change, balance, note)
    values (new.product_id, -new.quantity, coalesce(last, 0) - new.quantity, 'order ' || new.id);
    return new;
end $$;

grant select, insert on stock_log to shop;
create trigger stock_log after insert on orders
for each row execute function write_stock_log();
