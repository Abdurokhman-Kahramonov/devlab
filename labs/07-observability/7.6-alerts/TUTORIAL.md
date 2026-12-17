A dashboard helps only while somebody looks at it. An **alert** looks all the time, and calls you. In this
lesson you write a rule, try it with made-up numbers, and follow an alert on its way from **Prometheus** through
**Alertmanager** to a message. You also learn why "alert on everything" is as bad as no alerts.

Press **Run it** to try each command in the terminal.

## Two programs, two jobs

- **Prometheus** knows the numbers. It decides *whether* something is wrong, with **alert rules**.
- **Alertmanager** knows the people. It decides *who* hears about it, and *how often*: it puts alerts together,
  sends them on (e-mail, Slack, a phone service, any web address) and says when all is well again.

Both run here, but they don't know each other yet:

```run
curl -s http://mon:9090/api/v1/alertmanagers | jq .data
```

```quiz
Ten servers lose their network at the same moment. Who makes one message out of ten alerts?
- [ ] Prometheus
- [x] Alertmanager
- [ ] Grafana
```

## An alert rule

A rule is a PromQL question. **Any result means: something is wrong.** No result means: all is well. Make a
folder to practise in, and a rule for a tea machine:

```run
mkdir -p ~/practice && cd ~/practice
```

```run
printf '%s\n' 'groups:' '  - name: kitchen' '    rules:' '      - alert: TeaTooCold' '        expr: tea_temperature_celsius < 60' '        for: 10s' '        labels:' '          severity: ticket' '        annotations:' '          summary: The tea has only {{ $value }} degrees' > ~/practice/tea.yml && cat ~/practice/tea.yml
```

- `expr` is the question.
- `for` is patience: it has to be true this long without a break. Until then the alert is **pending**; after
  that it is **firing**.
- `labels` are for sorting: who needs to know, and how urgent is it?
- `annotations` are for the person who reads it at 3 a.m.

Is it written correctly?

```run
promtool check rules ~/practice/tea.yml
```

```quiz
A rule has `for: 5m`. The condition is true for 4 minutes, then false for one second, then true again. When does it fire?
- [ ] One minute later
- [x] Five minutes after it became true again
- [ ] Immediately
> `for` starts again from zero each time. That keeps short hiccups quiet.
```

## Try a rule without breaking anything

You can't cool down the real tea only for a test. `promtool` can play made-up numbers to your rule.
Here the tea is at 80 degrees for three measurements, and then at 50 (`50x6` means 50 and six more times
50), one measurement every 5 seconds:

```run
printf '%s\n' 'rule_files: [tea.yml]' 'evaluation_interval: 5s' 'tests:' '  - interval: 5s' '    input_series:' '      - series: tea_temperature_celsius' '        values: 80 80 80 50x6' '    promql_expr_test:' '      - expr: ALERTS{alertname="TeaTooCold"}' '        eval_time: 20s' '        exp_samples: [{labels: "ALERTS{alertname=\"TeaTooCold\",alertstate=\"pending\",severity=\"ticket\"}", value: 1}]' '      - expr: ALERTS{alertname="TeaTooCold"}' '        eval_time: 30s' '        exp_samples: [{labels: "ALERTS{alertname=\"TeaTooCold\",alertstate=\"firing\",severity=\"ticket\"}", value: 1}]' > ~/practice/test.yml
```

```run
cd ~/practice && promtool test rules test.yml
```

After 20 seconds the alert is pending, after 30 it fires: `SUCCESS`. The test proves the rule before the
kitchen is in trouble. `ALERTS` is a metric that Prometheus writes by itself, one line for each alert.

## The way to a person

Alertmanager's configuration has two parts. **receivers** are the addresses, **route** says who gets what:

```run
cat /etc/alertmanager/alertmanager.yml
```

Nobody gets anything yet. A bigger example, for the kitchen:

```run
printf '%s\n' 'route:' '  receiver: mailbox' '  group_by: [room]' '  group_wait: 30s' '  routes:' "    - matchers: ['severity=\"page\"']" '      receiver: cook' 'receivers:' '  - name: mailbox' '  - name: cook' > ~/practice/alertmanager.yml && amtool check-config ~/practice/alertmanager.yml
```

An alert goes through the `routes` from top to bottom. The first one that matches its labels takes it; if none
does, the `receiver` at the top gets it. `amtool` can tell where an alert would go:

```run
amtool config routes test --config.file=$HOME/practice/alertmanager.yml severity=page room=kitchen
```

```run
amtool config routes test --config.file=$HOME/practice/alertmanager.yml severity=ticket room=kitchen
```

## One message, not forty

- `group_by: [room]`: alerts with the same `room` go into one message.
- `group_wait`: wait this long before the first message. Trouble seldom comes alone.
- `group_interval`: wait this long before telling about changes in the same group.
- `repeat_interval`: if it's still not fixed, remind people after this time.

When a problem is over, Alertmanager sends one more message: **resolved**. Nobody has to look whether it's
still burning.

```quiz
`group_by: [alertname]`. ShopDown and DiskAlmostFull start together. How many messages?
- [ ] One
- [x] Two, one for each name
- [ ] None
```

## When should a phone ring?

A phone that rings too often is ignored, also on the night when it matters. Before you make an alert that
wakes somebody, ask:

1. **Do users suffer?** "Too many answers are errors" is good. "The CPU is at 90 %" may be just a busy day.
2. **Can somebody do something about it now?** If it can wait until morning, make a *ticket*.
3. **Does it go away by itself?** Then use a longer `for`.

## What you learned

| Command | What it does |
|---|---|
| `promtool check rules FILE` | Are the rules written correctly? |
| `promtool test rules FILE` | Play made-up numbers to the rules |
| `amtool check-config FILE` | Is Alertmanager's file all right? |
| `amtool config routes test … LABEL=VALUE` | Who would get this alert? |

Now open **Practice**: the shop needs three good alerts, and a phone that rings only for two of them.
