A **load balancer** is one address in front of several servers that do the same job. It passes each
request on to one of them (a **backend**), so the load is shared and one broken server doesn't take
the site down. nginx can do this with a few lines. In this lesson, on **lb**, you look at the
machines, build a small load balancer over two practice backends on lb itself, and break one of
them in two different ways to see what visitors would feel.

Use the **lb** terminal tab. Press **Run it** to try each command there.

## Three machines

lb knows the other machines by name, from `/etc/hosts` (devlab writes it at every Start):

```run
getent hosts web1 web2
```

Ask each backend directly, without nginx:

```run
curl -s http://web1:8080/
```

```run
curl -sS http://web2:8080/
```

curl gives up after a few milliseconds ("Couldn't connect to server"): web2's machine is up, but
nothing listens on port 8080, so its kernel **refused** the connection at once. That's the first
thing to fix in the task (on web2).

```quiz
`curl http://web2:8080/` fails within milliseconds: the connection was refused. What does that tell you?
- [x] The machine answered, but no program listens on that port
- [ ] The machine is switched off
- [ ] nginx on lb is broken
```

## Two practice backends

Two tiny web servers on lb, ports 9201 and 9202, each with a page that says who it is (`systemd-run`
starts a command as a temporary service, as in lab 2.4):

```run
sudo mkdir -p /srv/practice-a /srv/practice-b && echo 'backend A' | sudo tee /srv/practice-a/index.html && echo 'backend B' | sudo tee /srv/practice-b/index.html
```

```run
sudo systemd-run --unit=practice-a -p DynamicUser=yes python3 -m http.server 9201 --bind 127.0.0.1 --directory /srv/practice-a
```

```run
sudo systemd-run --unit=practice-b -p DynamicUser=yes python3 -m http.server 9202 --bind 127.0.0.1 --directory /srv/practice-b
```

Python needs a second to start. Then:

```run
curl -s http://127.0.0.1:9201/ && curl -s http://127.0.0.1:9202/
```

## An upstream group

An **upstream** block gives a group of backends one name; `proxy_pass http://NAME;` sends requests
to the group. This practice site listens on port 8081 (port 80 stays as it is):

```run
printf 'upstream practice_pool {\n    server 127.0.0.1:9201;\n    server 127.0.0.1:9202;\n}\n\nserver {\n    listen 8081;\n\n    location / {\n        proxy_pass http://practice_pool;\n    }\n}\n' | sudo tee /etc/nginx/sites-available/practice-pool
```

```run
sudo ln -s /etc/nginx/sites-available/practice-pool /etc/nginx/sites-enabled/ && sudo nginx -t && sudo systemctl reload nginx
```

Six requests in a row:

```run
for i in $(seq 6); do curl -s http://127.0.0.1:8081/; done
```

A, B, A, B…: by default nginx takes the backends in turn (**round robin**). Other methods exist:
`ip_hash` sends each visitor's address always to the same backend, which is why a test from a
single machine would then only ever see one of them.

```quiz
An upstream has two servers and no other settings. Six requests come in. Who answers?
- [x] Each server three times, in turn
- [ ] Always the first server, the second is a spare
- [ ] A random one each time
```

## A backend that goes silent

A crashed app makes the machine answer "no" at once. A hung machine, a broken network card or a
firewall that drops packets is worse: nothing comes back at all, and the other side can only wait.

lb's firewall can make that happen. `iptables -I OUTPUT` adds a rule for packets lb sends out;
this one drops everything to port 9202 (`-o lo`: on the machine's own loopback network), so backend
B goes silent:

```run
sudo iptables -I OUTPUT -o lo -p tcp --dport 9202 -j DROP
```

Now time four requests. `-w '%{time_total}\n'` prints how long each took; `-m 5` makes curl give up
after 5 seconds (a visitor's patience):

```run
for i in 1 2 3 4; do curl -s -m 5 -o /dev/null -w '%{http_code} %{time_total}\n' http://127.0.0.1:8081/; done
```

Every other request takes 5 seconds and gets code `000`: curl gave up. nginx was still waiting for
B's connection, and would have waited much longer. Remove the rule (`-D` with the same rule
deletes it):

```run
sudo iptables -D OUTPUT -o lo -p tcp --dport 9202 -j DROP
```

## A backend that refuses

The same test with `REJECT`: the firewall answers "no" at once, like a machine whose app is down:

```run
sudo iptables -I OUTPUT -o lo -p tcp --dport 9202 -j REJECT --reject-with tcp-reset
```

```run
for i in 1 2 3 4; do curl -s -m 5 -o /dev/null -w '%{http_code} %{time_total}\n' http://127.0.0.1:8081/; done
```

All `200`, all fast. nginx got an error from B, tried A for the same request, and the visitor never
noticed. nginx wrote it down:

```run
sudo tail -n 3 /var/log/nginx/error.log
```

`connect() failed (111: Connection refused)` and maybe `upstream server temporarily disabled`:
after a failure nginx leaves that backend alone for a while. Remove the rule:

```run
sudo iptables -D OUTPUT -o lo -p tcp --dport 9202 -j REJECT --reject-with tcp-reset
```

```run
sudo iptables -S OUTPUT
```

`-S` lists the rules: only `-P OUTPUT ACCEPT` should be left.

## The settings that decide

nginx tries the next backend when one fails, but a silent one only "fails" when nginx stops waiting.
Each wait has its own setting (in `location` or `server`), and failures are remembered per server:

| Setting | What it does |
|---|---|
| `proxy_connect_timeout` | How long to wait for a backend to accept the connection (60 s by default) |
| `proxy_read_timeout` | How long to wait for the answer once connected (60 s by default) |
| `proxy_next_upstream` | Which failures make nginx try the next backend (by default `error` and `timeout`) |
| `max_fails=N` | On a `server` line: N failures mark the backend as down (default 1) |
| `fail_timeout=T` | On a `server` line: the time window for those failures, and how long a down backend is left alone (default 10 s) |

```quiz
web1 drops every packet. Which setting decides how long a visitor waits before nginx tries web2?
- [x] proxy_connect_timeout
- [ ] proxy_read_timeout
- [ ] fail_timeout
> The connection to web1 is never accepted, so nginx is stuck in the connect step.
```

Try a small value on the practice site yourself (`sudo nano /etc/nginx/sites-available/practice-pool`,
reload, and repeat the silent test), then come back here to clean up.

## Clean up

```run
sudo rm /etc/nginx/sites-enabled/practice-pool /etc/nginx/sites-available/practice-pool && sudo nginx -t && sudo systemctl reload nginx
```

```run
sudo systemctl stop practice-a practice-b
```

```run
sudo rm -r /srv/practice-a /srv/practice-b
```

## You're ready

| Command | What it does |
|---|---|
| `upstream NAME { server HOST:PORT; … }` | A group of backends |
| `proxy_pass http://NAME;` | Sends requests to the group |
| `listen 80 default_server;` | The site that answers when no name matches (and for the bare address) |
| `sudo iptables -I OUTPUT -d ADDR -p tcp -j DROP` | Makes ADDR silent for this machine (`-D` removes it) |
| `curl -s -o /dev/null -w '%{time_total}\n' URL` | How long a request took |
| `for i in $(seq 6); do curl -s URL; done` | Several requests in a row |
| `sudo tail /var/log/nginx/error.log` | What nginx saw when a backend failed |

Press **Go to practice**.
