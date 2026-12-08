# The orders table is gone

It's 09:12. A clean-up script meant for the test database ran against production, and the shop's
`orders` table is gone. Customers can't check out. The rest of the database is fine and up to date,
including two products the team added a couple of days ago. Your job is to bring `orders` back from
the nightly backups without losing anything else.

On `db`, PostgreSQL runs the shop's database `shop` (role `shop`). The nightly backup job writes a
dump of it to `/var/backups/postgres/` and keeps the last three. Its log is
`/var/log/pg-backup.log`.

A **dump** is a copy of a database made by `pg_dump`. These are in the **custom format** (`-Fc`): a
single file with a table of contents that `pg_restore` can read, so you can restore just a part of
it.

## Your task
1. Find the newest dump that is really usable. Don't trust a file just because it is there.
2. Bring back `orders` from it, completely: its rows, the way it numbers new orders, and its rules
   (the primary key and the link to `products`), so the shop can store new orders again.
3. Leave everything else as it is. `products` stays the same table, with today's products in it.

Orders placed after that dump can't come back from a backup; the team will enter them again from
the order emails.

## Done when
- The table `orders` exists in the database `shop` again.
- It has exactly the rows of the newest good dump.
- It has its primary key on `id` and its foreign key from `product_id` to `products`, and the
  foreign key is validated (not left `NOT VALID`: every row was checked against `products`).
- The shop can store a new order: as the role `shop`, without giving an `id`. (The check tries
  this in a transaction and rolls it back, so it leaves no order behind.)
- The two products added after that dump are still there.
- `products` is still the same table: not dropped and created again by a restore.

## Commands you'll use
`ls -l`, `less`, `sudo -u postgres psql`, `\dt`, `\d TABLE`, `sudo -u postgres pg_restore`
(`-l`, `-L`, `-f`, `-d`), `createdb`, `dropdb`, `nano`.
