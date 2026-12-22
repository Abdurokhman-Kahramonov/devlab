Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

In lab 8.3 you broke into somebody else's shop. Now it is your own, and you have its source code.
In this lesson you learn how an attacker reads other tables through a search field, how a **bound
parameter** stops that for good, which pages of a Spring Boot app must never be public, and what to
do with a password that has leaked.

## Meet the shop

The shop runs on **sec** as a service, behind nginx. It is broken on purpose, so it answers only
inside this machine. Its new search takes a text in `q`:

```run
curl -s 'http://sec/api/products/search?q=mug' | jq
```

A text with spaces or quotes must be encoded before it can stand in an address. `curl` does it for
you: `-G` puts the data into the address, `--data-urlencode` encodes it.

```run
curl -s -G --data-urlencode 'q=rubber duck' http://sec/api/products/search | jq
```

This is the service, and where its settings come from:

```run
systemctl cat shop
```

## Where the hole is

The shop's code is in `~/shop-src`. A program is open to **SQL injection** when it glues text from
a user into a query. In Java that looks like this:

```java
String sql = "select * from orders where city = '" + city + "'";
```

With the city `Oslo` that is a fine query. With a `'` in the city, the rest of the text becomes part
of the query. When you read code, search for `+` next to SQL:

```run
grep -rnE "select .*from" ~/shop-src/src/main/java
```

```quiz
Why does the name O'Brien break a glued query?
- [x] Its ' ends the text early, and the database can't read the rest
- [ ] Names must be written in capital letters
- [ ] The database doesn't allow Irish names
> The same accident that breaks O'Brien is what an attacker uses on purpose.
```

## Reading another table: union

`union` joins the results of two queries into one list. PostgreSQL shows it without any table,
with two made-up lists:

```run
sudo -u postgres psql -c "select id, name from (values (1,'pen')) as shop(id,name) union select id, secret from (values (7,'from another table')) as other(id,secret)"
```

The rules an attacker has to follow:
- Both queries need the **same number of columns**. Too few or too many gives an error, so they
  just try until it fits.
- The columns need **matching types**: text under text, numbers under numbers. A `0` fills a number
  column nobody needs.
- The leftover of the original query must go: `--` turns the rest of the line into a comment.

If the first query finds nothing (search for a word no product has), only the rows of the second
one are left.

Which tables are there? The database keeps lists of its own tables and columns, readable by
everybody who can log in: `information_schema.tables` and `information_schema.columns`.

```run
sudo -u postgres psql -c "select column_name, data_type from information_schema.columns where table_name = 'pg_database' limit 3"
```

```quiz
A search selects 3 columns: number, text, text. Which second query fits?
- [ ] union select name from customers
- [x] union select 0, name, email from customers
- [ ] union select name, email, 0 from customers
> Three columns, and each type matches the one above it.
```

## The cure: bound parameters

Filtering out `'` or words like `union` looks like a fix, but it breaks real names, and attackers
know many ways to write the same thing. The real cure keeps the query and the value apart: the
query has a **placeholder**, and the value travels separately. The database has already understood
the query when the value arrives, so the value can never become SQL.

In PostgreSQL itself, `prepare` shows it. `$1` is the placeholder, and the "attack" is just a
strange text that isn't equal to `pen`:

```run
sudo -u postgres psql -c "prepare find(text) as select 'found it' where 'pen' = \$1" -c "execute find('pen')" -c "execute find('x'' or ''a''=''a')"
```

In Java (Spring's `JdbcTemplate`) the placeholder is a `?`, and the values follow at the end:

```java
jdbc.query("select * from orders where city = ?", rowMapper, city);
```

There are no quotes around the `?`. For a search with `like` or `ilike` (the same, but upper and
lower case don't matter), the `%` signs that mean "anything" are part of the value:
`"%" + city + "%"`.

```quiz
Where does the % of a "contains" search go?
- [ ] Around the placeholder: ilike '%?%'
- [x] Into the value: ilike ? with "%" + text + "%"
- [ ] It isn't possible with a placeholder
> Inside quotes, the ? would be an ordinary question mark, not a placeholder.
```

## Actuator: pages for operators

Spring Boot apps have a part called **Actuator**: pages for the people who run the app. This lists
the ones that are open now:

```run
curl -s http://sec/actuator | jq -r '._links | keys[]'
```

| Page | What it does |
|---|---|
| `health` | is the app well? Load balancers and Kubernetes ask it |
| `prometheus` | numbers for monitoring |
| `env` | every setting, and here also the passwords among them |
| `heapdump` | a copy of the app's whole memory: passwords, customers' data, everything |
| `loggers` | shows and changes how much the app logs |

Which ones answer over the web is one line in `application.yaml`. For example, only `health` and
`info`:

```yaml
management:
  endpoints:
    web:
      exposure:
        include: health,info
```

`*` means all of them. A list of what is allowed is safer than a list of what isn't: a page that
comes with the next version stays closed.

Stack traces are the same kind of leak: useful for you, but also for a stranger. The error's
details are in the log anyway:

```run
journalctl -u shop -n 5 --no-pager
```

## A leaked secret stays leaked

If a password was readable for an hour, somebody may have it. Closing the page doesn't take it back.
So: **rotate** it, which means make a new one and make the old one worthless. For a database user:

1. Make a new random password: `openssl rand -hex 16`.
2. Give it to the database: `alter role NAME password '…'`.
3. Give it to every program that uses it, and restart them. Here that is the file
   `/etc/shop/shop.env`.
4. Check that the old one is refused.

Try steps 1, 2 and 4 with a user made only for this:

```run
sudo -u postgres psql -c "create role trainee login password 'old-one'" -c "alter role trainee password 'new-one'" && PGPASSWORD=old-one psql -h 127.0.0.1 -U trainee postgres -c 'select 1'
```

`password authentication failed`: the old password is worthless. Remove the user again:

```run
sudo -u postgres psql -c "drop role trainee"
```

Between steps 2 and 3 the shop still has its open connections, but can't make new ones. So do them
quickly one after the other.

```quiz
The page that showed the password is closed. Why still change the password?
- [x] Whoever read it before can still log in with it
- [ ] The database deletes old passwords by itself
- [ ] To make the shop faster
> Closing the hole stops the next thief, rotating stops the one who was already there.
```

## Build and deploy

The shop is built with **Maven**. On sec it works offline, from files that are already there:

```run
cd ~/shop-src && mvn -q package && ls -l target/shop.jar
```

A build changes nothing in the running shop. For that you put the new jar in place and restart:
`sudo install -m 644 target/shop.jar /opt/shop/shop.jar`, then `sudo systemctl restart shop`. The
shop needs about ten seconds until it answers again. If it doesn't, `journalctl -u shop -n 50`
says why.

After a few failed starts in a row systemd gives up, and refuses even a good one for a while: "Start
request repeated too quickly". When you have fixed the reason, clear the counter and start again:
`sudo systemctl reset-failed shop`, then `sudo systemctl restart shop`.

| Command | What it does |
|---|---|
| `curl -s -G --data-urlencode 'q=TEXT' URL` | send any text in an address |
| `curl -s URL \| jq -r '.[].name'` | only the names from a JSON list |
| `sudo -u postgres psql` | SQL as the database's administrator |
| `openssl rand -hex 16` | a random password |
| `mvn -q package` | build the shop into `target/shop.jar` |
| `sudo install -m 644 FILE TARGET` | copy a file into place |
| `sudo systemctl restart shop` | start the shop again with the new jar and settings |
| `sudo systemctl reset-failed shop` | forget the failed starts, so it may start again |
| `journalctl -u shop -n 50` | the shop's last log lines |
