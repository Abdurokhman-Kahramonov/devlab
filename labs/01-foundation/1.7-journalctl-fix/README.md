# The service won't start (read the logs)

A colleague "improved" the shop's service on `lab1` before going on holiday. Since then the shop is
down: `systemctl status shop` shows it starting, dying, and starting again. Nobody knows what was
changed.

Logs are the first place to look, so use them to find out what's wrong and fix it.

Good to know: the shop doesn't need a database server on this machine. Without database settings
it uses its own built-in, in-memory database.

## Your task
1. Find out why `shop.service` keeps failing. Read its logs.
2. Fix the service so the shop runs again, still as the `shop` service, still from
   `/opt/shop/shop.jar`, still as the user `shop`.

## Done when
- `shop.service` is active and still enabled.
- `http://localhost:8080/actuator/health` answers `UP`.
- It is still `/opt/shop/shop.jar` running as the user `shop`.

## Commands you'll use
`systemctl status shop`, `journalctl -u shop` (try `-e`, `-n 50`, `--since "5 min ago"`),
`systemctl cat shop`, `sudo nano`, `sudo systemctl daemon-reload`, `sudo systemctl restart shop`.
