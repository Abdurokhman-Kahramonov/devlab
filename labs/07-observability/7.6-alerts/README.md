# Wake me up only if it matters

On Saturday night the shop was down for three hours. Prometheus knew it after five seconds, but nobody looks
at a graph on Saturday night. On Monday an eager colleague made an alert for everything, and the phone rang
41 times. Now it lies in a drawer.

You do it properly: few alerts, each one worth getting up for.

Ready on this VM:

| Program | Address inside the VM | State |
|---|---|---|
| Prometheus | `127.0.0.1:19090`, `/etc/prometheus/prometheus.yml` | watches the jobs `shop` and `node`, has no rules |
| Alertmanager | `127.0.0.1:19093`, `/etc/alertmanager/alertmanager.yml` | runs, tells nobody |
| the **pager** (your phone) | `http://127.0.0.1:9095/page` rings, `http://127.0.0.1:9095/ticket` only writes a ticket | writes every message into `/var/lib/pager/messages` |

## Your task
1. Write three **alert rules** into a file in `/etc/prometheus/rules/`, and let Prometheus load it. Each one has
   to be true for **15 seconds** before it fires:

   | Alert | When | Label `severity` |
   |---|---|---|
   | `ShopDown` | Prometheus can't reach the shop | `page` |
   | `ShopErrors` | **more than 10 %** of the shop's answers in the last **30 seconds** are 5xx | `page` |
   | `DiskAlmostFull` | **less than 10 %** of the disk `/` is still available | `ticket` |

2. Let Prometheus send its alerts to **Alertmanager**.
3. In Alertmanager: alerts with `severity: page` go to the address `/page`, all others to `/ticket`. Alerts of
   the **same severity** that start together arrive in **one** message. Wait **5 seconds** before the first
   message (`group_wait`) and **10 seconds** before the next one about the same group (`group_interval`).

The times are short so that you can watch. In real life, use minutes: `for: 5m`, `group_wait: 30s`.

To see an alert, break the shop: `curl -X POST 'http://127.0.0.1:8080/chaos/errors?percent=50'` makes half of
its answers fail, and `curl -X POST http://127.0.0.1:8080/chaos/reset` ends it.

## Done when
- A shop that is away for 10 seconds wakes nobody; a shop that is down does. (The check tries your rules with
  made-up numbers, also for the disk.)
- Real errors arrive on `/page` within a minute, and a second message says **resolved** when they are over.
- Two alerts of the same severity arrive together, and a ticket doesn't ring the phone.

The check makes real errors and waits for the messages, so it takes **one to two minutes**. It also sends test
alerts of its own, called `CheckA`, `CheckB` and `CheckC`; you will find them among the messages.

## Commands you'll use
`sudo nano`, `promtool check rules`, `promtool check config`, `amtool check-config`,
`sudo systemctl reload prometheus alertmanager`, `sudo tail -f /var/lib/pager/messages`.
