"It's slow" is the hardest complaint there is: nothing is broken, no error, no red light. This short lesson is
your map for the boss. You learn to **split** the problem with three questions, until only one small part is
left. You practise with the tea bar's logs and a table of your own; the shop stays untouched.

Press **Run it** to try each command in the terminal.

## Don't guess, split

The worst thing to do with a slow system is to change five things and hope. Look first. Three questions
cut the problem down:

| Question | What it tells you |
|---|---|
| **Where?** Compare the time at two places on the way | Which part loses the time |
| **When?** Always, or with a rhythm? | Whether something *else* causes it, at certain times |
| **Who?** Every request, or only one kind? | Which piece of the part it is |

And a rule: **one change, then look again.** With several causes at once, the second one often shows only when
the first is gone.

## Where? Compare two places

At the tea bar, a request passes the **door** first and then the **kitchen**. Each writes down how long it took,
with the same request id. How slow is the door?

```run
jq -s 'map(.ms) | sort | {half: .[length/2|floor], slowest: .[-1]}' ~/practice/door.log
```

Half of the guests wait 14 milliseconds or less, but some wait for seconds. Take the slow ones at the door, and
ask the kitchen about the same requests:

```run
cd ~/practice && jq -r 'select(.ms > 2000) | .requestId' door.log | head -n 6 | while read -r id; do echo "$id door: $(jq -r "select(.requestId==\"$id\").ms" door.log) kitchen: $(jq -r "select(.requestId==\"$id\").ms" kitchen.log)"; done
```

Some requests were slow at the door, but fast in the kitchen. Their time was lost **between** the two: a wrong
address, a long queue, a network. No graph of the kitchen will ever show that.

```quiz
nginx logs 3 seconds for a request, the app logs 0.01 seconds for the same one. Where do you look?
- [x] At nginx's configuration, and at the network between the two
- [ ] In the app's code
- [ ] In the database
> The app had it for 0.01 seconds only. The database is even further behind.
```

## When? Look for a rhythm

Others were slow in the kitchen too. When?

```run
jq -r 'select(.ms > 2000) | .time[11:16]' ~/practice/kitchen.log | uniq -c
```

Minutes 03, 08, 13, 18: every five minutes, for a minute. No customer comes with such a rhythm. **A clock does**:
a timer, a cron job, a backup. On a graph you see it as teeth, like a comb. Then look for the program that
writes into its own log at the same times.

```quiz
Every hour at :15, everything is slow for two minutes. What do you look for?
- [x] A timer or cron job that starts at :15
- [ ] More memory
- [ ] A customer with a slow phone
```

## Why does a timer slow down others?

Because both want the same thing. Sometimes it's the CPU or the disk. In databases it's often a **lock**: who
changes or locks a table makes everybody else wait until the end of the transaction. Nothing is busy then: the CPU
sleeps, the disk sleeps, and all wait. So a quiet server can be a slow one.

## Who? One kind of request

If only one path is slow, look at what only this path does. Very often that is a database statement that
reads too much. PostgreSQL can explain how it finds a row. Here is a table with 300 000 cups, only for this one
command:

```run
sudo -u postgres psql -q -c 'create temp table cups as select g as id, g % 5000 as guest from generate_series(1, 300000) g' -c 'explain analyze select * from cups where guest = 42' 2>/dev/null | grep -E 'Scan|Time'
```

`Seq Scan` means: from the first row to the last, 300 000 of them, to find 60. Now the same with an **index**:

```run
sudo -u postgres psql -q -c 'create temp table cups as select g as id, g % 5000 as guest from generate_series(1, 300000) g' -c 'create index on cups (guest)' -c 'explain analyze select * from cups where guest = 42' 2>/dev/null | grep -E 'Scan|Time'
```

It looks up 42 in the index and reads only these rows. The bigger the table, the bigger the difference. That is
why a missing index is so nasty: with a hundred rows nobody notices, and it gets a little slower every day.

```quiz
A page was fast in January and is slow in December, and nobody changed anything. What fits best?
- [x] A table has grown, and something reads all of it
- [ ] The CPU has become older
- [ ] A lock
```

## Strange is not wrong

Once you look closely, everything looks suspicious. Before you "repair" something, ask: **does it happen at the
same time as the problem, and would it explain it?**

- A CPU that is busy with `nice` work only uses what nobody else wants.
- Java's memory goes up and down like a zigzag. That is how it cleans up.
- A few 404s are customers with old links.

## Make it last

A repair counts when it survives the next restart: in a file, not only in memory. And write down what it was, and
the query that shows it. The next person with the same problem will find your note.

Now open **Practice**: three causes, and a phone that doesn't stop ringing.
