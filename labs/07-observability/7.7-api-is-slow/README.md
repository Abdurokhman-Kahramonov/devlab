# Boss: the API is slow

It's the week before Christmas, and the phone at Acme Tea Co. doesn't stop:

> "Your shop takes ages to open. Sometimes it's quick, then it isn't."
> "I clicked *Order* and had time to make a tea. From another shop."
> "We restarted everything on Monday. It was no better on Tuesday."

Everything you built in this module is here and works: metrics in Prometheus, logs in Loki, dashboards in
Grafana, alerts on the pager. Nobody has looked at them yet. Find out why the shop is slow **from what they
show**, and repair it for good.

| | |
|---|---|
| Grafana | the button **Open Grafana**, `learner` / `learner-devlab`; dashboards *Shop* and *Server*; **Explore** for Loki |
| Logs in Loki | `app` = `shop`, `nginx`, `nginx-errors`, `postgres`, `nightly-report`, `backup` |
| The way of a request | customer → nginx (port 80) → shop (port 8080) → PostgreSQL (database `shop`) |
| PostgreSQL's log | has every statement that took longer than 0.25 s, and how it was done |
| Into the database | `sudo -u postgres psql shop` |

There are **three** causes, each in another part of the system. Each one is in a configuration or in the
database, so a restart doesn't help. And not everything that looks strange is wrong.

## What your colleagues say
- The **backup** of the old invoices runs for days and may not be stopped. It uses only the CPU that nobody else
  wants.
- Some customers follow an **old link** and get a 404. That's fine.
- The accountants need the **report** every night at 03:00.
- The tax office demands the **stock log** (the table `stock_log`): every order has to be written into it, and
  nothing in it may be deleted.

## Your task
1. Find the three causes and repair them, so that they stay repaired.
2. Write `~/answers/report.txt`, two lines for each cause, each cause on its own: what it was, in your own words and with the name of
   the program or table, and the **query** (PromQL or LogQL) that shows it.

   ```
   cause: the teapot service was asleep every Monday
   proof: {app="teapot"} |= "asleep"
   ```

## Done when
- Nobody waits longer than a second, and an order takes less than 0.15 seconds. The check restarts the shop and
  nginx, and is a customer itself for more than a minute.
- Every request gets an answer (no errors), and nginx sends none of them to a server that is gone. (A server that is gone has no place in nginx's
  configuration either, unless it is marked `down` or `backup`.)
- The backup still runs as before, also after a restart: nice 19, at most 80 % of a CPU.
- The customers still run, also after a restart, some of them with the old link.
- The report is planned for 03:00 every night, and still works; the stock log gets every order, with
  the right balance, and keeps every row; the monitoring runs.
- The report names the three causes, and its queries find something. The check runs them.

The check takes about **two minutes**.

## Commands you'll use
Grafana and `logcli` first. Then, depending on what you find: `sudo nano`, `sudo nginx -t`, `systemctl cat`,
`systemctl list-timers`, `sudo systemctl edit --full`, `sudo -u postgres psql shop`.
