# nginx as a reverse proxy for the shop

The shop on `web1` runs as `shop.service` and is open to the whole network on port `8080`, so
customers type `:8080` and every request goes straight to the Java app. The team wants the usual
setup: customers come in on port 80 through nginx, the app hides behind it, and during a deploy
they see a friendly page instead of a raw error.

nginx is already installed (with its stock site), and `shop.service` is running.

## Your task
1. Make nginx on port 80 a **reverse proxy** for the shop: a server that takes each request and
   passes it on to a program behind it (here `http://127.0.0.1:8080`), then sends the answer back.
   Port 80 must serve the shop whatever name or address a visitor uses.
2. Pass these request headers to the shop, so it knows who really asked and how: `Host`,
   `X-Real-IP`, `X-Forwarded-For` and `X-Forwarded-Proto`.
3. Make the shop listen on `127.0.0.1` only, so nobody can go around nginx. The shop reads its listen
   address from the environment variable `SERVER_ADDRESS`. Don't edit `shop.service` itself: put
   the setting in a **drop-in** (a small extra file that adds to or overrides a unit's settings).
4. When the shop is down (nginx then answers `502`, `503` or `504`), visitors get the maintenance
   page the designer left in `~/maintenance.html`.

The shop needs 20-30 seconds to start after a restart; nginx shows `502` until then.

## Done when
- `shop.service` answers on `127.0.0.1:8080`.
- `http://localhost/api/products` (port 80, through nginx) returns the shop's product list.
- Port 8080 doesn't answer on web1's own network address (`hostname -I`), only on `127.0.0.1`.
- nginx's configuration (`sudo nginx -T` prints all of it) sets the `Host`, `X-Real-IP`,
  `X-Forwarded-For` and `X-Forwarded-Proto` headers with `proxy_set_header`.
- With the shop stopped, port 80 answers with status 502, 503 or 504 and shows the maintenance
  page. To test this, the check stops `shop.service` for a moment and starts it again afterwards,
  so Check takes about half a minute longer.

## Commands you'll use
`sudo ss -ltnp`, `systemctl cat shop`, `sudo systemctl edit shop`, `sudo systemctl daemon-reload`,
`sudo systemctl restart shop`, `sudo nano`, `sudo nginx -t`, `sudo nginx -T`,
`sudo systemctl reload nginx`, `curl -i`.
