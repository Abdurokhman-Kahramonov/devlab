select (select count(*) from orders where id <= 40)
  || '|' || (select md5(string_agg(concat_ws(',', id, product_id, quantity, total_cents, created_at), ';' order by id)) from orders where id <= 40)
  || '|' || (select md5(string_agg(concat_ws(',', id, name, price_cents), ';' order by id)) from products where id <= 5)
