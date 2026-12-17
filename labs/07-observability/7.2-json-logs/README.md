# Follow one request through the logs

Acme Tea Co.'s **shop** is open and busy: about five requests a second arrive at **nginx** on port 80,
which passes them on to the shop (`shop.service`, port 8080). Then the phone rings:

> "I've been trying to order the same tea all day. It fails **every time**. All I get is *400 Bad
> Request*. What is wrong with my order?"

nginx already writes a log line in **JSON** for every request, to `/var/log/nginx/shop.log`, and gives
each request an **id** that it passes on to the shop. But the shop logs plain text, says nothing about
single requests, and drops the id. So nobody can connect the two.

The shop reads its settings from `/etc/shop/shop.env` when it starts:

| Setting | Now | Can be |
|---|---|---|
| `LOG_FORMAT` | `plain` | `plain` (text) or `ecs` (JSON, one object per line) |
| `LOG_REQUESTS` | not set (`false`) | `true`: one line per request, with its `requestId`, `method`, `path` and `status` |

## Your task
1. Make the shop log **JSON**, with **a line for every request**.
2. Find one of the customer's failing orders and follow its request id to the **reason**. Write two lines to
   `~/answers/order.txt`:

   ```
   id=THE REQUEST ID OF ONE FAILED ORDER
   product=THE PRODUCT NUMBER THAT IS WRONG
   ```
3. The boss asks: "Is that the only thing that fails?" Pick **one full minute** after your change and count the
   shop's answers with a status of **400 or higher**, per path. Write them to `~/answers/errors.txt`: the
   minute as it is in the shop's log (`@timestamp`), then one line per path with the number first:

   ```
   minute=2026-12-31T23:59
   12 /some/path
   3 /another/path
   ```

Leave `customers.service` alone: it plays the customers.

## Done when
- Every line that the shop writes is JSON, and the check's own request is in there with its id.
- The same id leads from nginx's log to the shop's.
- `~/answers/order.txt` names a failed order and the right product.
- `~/answers/errors.txt` has the right numbers for your minute.
- The shop runs as `shop.service`, and the customers are still there.

## Commands you'll use
`sudo nano`, `sudo systemctl restart`, `journalctl -u shop -o cat`, `grep '^{'`, `jq`, `sort`,
`uniq -c`, `tail -f`.
