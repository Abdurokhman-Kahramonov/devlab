# The site is down at 3 am

Your phone wakes you at 03:04: the shop is down. The evening shift "made a few small changes" before
going home and didn't write down which. Nobody else is awake. Get the shop back, and leave a note
so the team knows what happened.

The shop runs on three machines, each with its own terminal tab. A visitor's request goes:

- **lb**: nginx on port 80 passes every request on to the shop on web1.
- **web1**: the shop, `shop.service` (Java), on port 8080. Its settings are in `/etc/shop/shop.env`.
- **db**: PostgreSQL with the shop's database `shop`. Only web1 may log in to it, as the user
  `shop`.

Yesterday all of it worked, and the shop's data is still on db. More than one thing may be wrong.

## Your task
1. Find out what is broken and fix it, on whichever machines need it. Fix the causes, not the
   symptoms: the shop must stay up, not only answer once.
2. Keep the data. Don't recreate the database or reinstall anything.
3. Write a short **postmortem** (a note about an incident: what happened, how it was found, how it
   was fixed, how to prevent it) in `~/postmortem.md` on **lb**.

## Done when
- **lb**: nginx runs, `nginx -t` finds no errors, and `http://lb/api/products` answers with the same
  products as before the outage.
- **web1**: the shop is ready (`/actuator/health/readiness` says `UP`), and it keeps running for
  20 seconds: no restart. `shop.service` has no memory limit, or one of at least 256 MB that the
  shop really fits in (the 20 seconds tell).
- **db**: PostgreSQL listens on db's network address; `pg_hba.conf` still lets nobody in from
  everywhere (no `trust` for network logins, no rule for every address or a whole network); the
  products are all still there, unchanged.
- The postmortem isn't checked, but the check reminds you if it's missing.

After a computer restart the machines get new addresses. nginx looks up web1's address when it
starts, so reload it on lb (`sudo systemctl reload nginx`) once the machines run again.

## Commands you'll use
`systemctl status`, `journalctl -u NAME`, `sudo nginx -t`, `ss -tlnp`, `curl -v`,
`systemctl cat`, `sudo systemctl daemon-reload`, `sudo -u postgres psql`, `psql -h db -U shop shop`.
