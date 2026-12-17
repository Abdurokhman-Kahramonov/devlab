# Collect all logs in one place

Since the angry customer, Acme Tea Co.'s shop logs JSON with a request id. But every question still means
logging in to the server, and knowing that the shop's lines are in the **journal** and nginx's in
`/var/log/nginx/shop.log`. Next month there will be three servers. The logs have to go to **one place**.

On this VM, two programs are installed for that, both as services:

| Program | Does | State |
|---|---|---|
| **Loki** (`loki`) | stores logs and answers questions, at `http://127.0.0.1:3100` | runs, and is empty |
| **Grafana Alloy** (`alloy`) | collects logs and sends them to Loki | runs, but `/etc/alloy/config.alloy` tells it nothing yet |

## Your task
1. Complete `/etc/alloy/config.alloy`, so that Alloy sends to Loki
   - the journal of **`shop.service`** (only that one), with the label `app="shop"`, and the line's level
     (`INFO`, `WARN`, `ERROR`) as the label `level`;
   - the file **`/var/log/nginx/shop.log`**, with the label `app="nginx"`.

   Send the lines as they are. Nothing that is different in every request may become a label: no request
   id, no path, no time, no duration.
2. Answer two questions with **LogQL**, Loki's language:
   - Customers keep following a link to a product that doesn't exist any more (status **404**). Write its
     number to `~/answers/missing.txt`.
   - Write a **query** to `~/answers/errors.logql` that counts, from the **shop's** log, the requests of
     the last **5 minutes** with a status of 400 or higher, **per path**.

## Done when
- A request that the check sends is in Loki within 30 seconds: from `shop` and from `nginx`, with the same id.
- `{app="shop", level="WARN"}` finds the warnings.
- The lines arrive as the shop wrote them: `| json` still finds their fields.
- No label has request ids, paths, durations or other values that never end.
- Only the shop's part of the journal goes to Loki, and `app` is only `shop` or `nginx`.
- Alloy starts at boot; after a restart it goes on, and no line is there twice.
- Both answers are right. The check runs your query.

## Commands you'll use
`sudo nano`, `alloy validate`, `sudo systemctl reload alloy`, `journalctl -u alloy`, `logcli labels`,
`logcli query`, `logcli instant-query`.
