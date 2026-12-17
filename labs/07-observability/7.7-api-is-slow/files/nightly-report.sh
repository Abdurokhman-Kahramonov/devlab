#!/usr/bin/env bash
# The report for the accountants: what is in stock, and what was sold. As the user postgres.
set -euo pipefail
echo "report started"
# Nobody may change a product while we count.
psql -X -q -At -d shop <<'SQL'
begin;
lock table products in access exclusive mode;
select 'counting ' || count(*) || ' products' from products;
select pg_sleep(14);
select 'orders so far: ' || count(*) from orders;
commit;
SQL
echo "report finished"
