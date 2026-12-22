# Fix the holes in our own shop

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

After the Juice Shop report your team looks at its own shop, and it isn't better. Last month
somebody added a **product search** in a hurry, opened every debug page "for a day", and let errors
show everything. Your job: prove that the search can be abused, close the holes in the source code
and settings, and replace the password that leaked on the way.

Everything is on **sec**:

- `shop.service` runs `/opt/shop/shop.jar` on `127.0.0.1:8080`, with its settings in
  `/etc/shop/shop.env`. nginx passes `http://sec/` on to it. The new search is
  `http://sec/api/products/search?q=mug`.
- PostgreSQL holds its database `shop`; the shop logs in as the user `shop`.
- The source code is in `~/shop-src`. Maven builds it offline, everything it needs is there.

This shop answers only inside sec, because it is broken on purpose: use the terminal, not your
browser.

## Your task
1. **Prove it.** The database has a table `staff_notes` that the shop never shows. One of the notes
   holds a **token**. Read it through the search, with `curl` only, and write the token into
   `~/answers/token.txt`.
2. **Fix the search** in the source code, so that input is only ever a value. People must still find
   every product by any part of its name, also `Captain's mug`, `Union Jack towel` and
   `Select blend coffee -- dark roast`.
3. **Close the debug pages.** Under `/actuator`, only `health` and `prometheus` may answer:
   monitoring needs those two.
4. **No more stack traces** in the shop's answers. They belong in its log.
5. Build the shop again from `~/shop-src`, install the new jar and restart it.
6. **Change the database password.** The open debug pages showed the old one to everybody, so
   closing them is not enough. The shop must work with the new password.

## Done when
- `~/answers/token.txt` holds the token.
- SQL typed into the search finds nothing and causes no error, through nginx and directly at
  `127.0.0.1:8080`. A filter in nginx alone doesn't count.
- Normal searches find the right products, also the three names above.
- `/actuator/health` and `/actuator/prometheus` answer; every other Actuator page doesn't, at both
  addresses.
- An unexpected error shows no stack trace.
- PostgreSQL refuses the old password for the user `shop`, and the shop works with the new one.
- The shop answers through `http://sec/`, and the shop and nginx start at boot.
- The running shop is built from `~/shop-src`, and all of this still holds after a restart of the
  shop and nginx.
- The products and the staff's notes are still in the database: the notes are not the problem.

## Commands you'll use
`curl -s -G --data-urlencode 'q=…' http://sec/api/products/search`, `jq`, `nano`,
`mvn package`, `sudo install`, `sudo systemctl restart shop`, `journalctl -u shop`,
`sudo -u postgres psql`.
