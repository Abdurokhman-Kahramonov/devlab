Most web apps don't face the internet themselves. A web server like nginx stands in front of them:
it takes every request, passes it on to the app, and sends the app's answer back. That is a
**reverse proxy**. It gives you one public port for many apps, a place for HTTPS and caching, and
a friendly page when the app is down, while the app itself stays hidden.

In this lesson you put nginx in front of a small practice app on port 8081 and change a service's
settings without touching its unit file. Press **Run it** to try each command in the terminal on
the right.

## The app behind the proxy

This machine already runs the shop as a service. See what listens, and on which addresses:

```run
sudo ss -ltnp
```

`*:8080` (or `0.0.0.0:8080`) means "port 8080 on **every** address": anyone on the network can
reach the app directly. `127.0.0.1:…` would mean "only from this machine". Behind a proxy, an app
should listen on `127.0.0.1`, so the only way in is through the proxy.

```quiz
An app listens on `127.0.0.1:9000`. Who can connect to it?
- [x] Only programs on the same machine, such as nginx
- [ ] Every machine on the network
- [ ] Nobody
```

## A practice app

Python has a tiny web server built in, which is perfect as a practice app. Give it a folder with
one page:

```run
sudo mkdir -p /srv/practice
```

```run
echo 'Hello from the practice app' | sudo tee /srv/practice/index.html
```

Now a service for it. Its address comes from an **environment variable** (a named setting a
program reads when it starts): `Environment=BIND_ADDRESS=0.0.0.0` sets it, and `${BIND_ADDRESS}`
in `ExecStart` uses it. Many apps read their settings this way.

```run
printf '[Unit]\nDescription=Practice app\n\n[Service]\nEnvironment=BIND_ADDRESS=0.0.0.0\nExecStart=/usr/bin/python3 -m http.server 9000 --bind ${BIND_ADDRESS} --directory /srv/practice\nUser=www-data\n' | sudo tee /etc/systemd/system/practice.service
```

```run
sudo systemctl daemon-reload && sudo systemctl start practice
```

Python needs a second or two to start. If the next command prints nothing, run it again:

```run
ss -ltn | grep 9000
```

`0.0.0.0:9000`: open to the whole network, like the shop.

## Change a setting with a drop-in

You could edit the unit file, but often you shouldn't: it may come from a package or from another
team, and an update would overwrite your change. A **drop-in** is a small extra file that adds to or
overrides a unit's settings. It lives in a folder named after the unit plus `.d`:

`/etc/systemd/system/NAME.service.d/override.conf`

`sudo systemctl edit NAME` opens exactly that file in an editor and reloads systemd when you save.
Here we write it with `tee` instead, so the Run button can do it:

```run
sudo mkdir -p /etc/systemd/system/practice.service.d
```

```run
printf '[Service]\nEnvironment=BIND_ADDRESS=127.0.0.1\n' | sudo tee /etc/systemd/system/practice.service.d/override.conf
```

As with any unit change, tell systemd to read the files again:

```run
sudo systemctl daemon-reload
```

Now `systemctl cat` shows the unit **and** its drop-in, in the order systemd reads them. For the
same variable, the value read last wins:

```run
systemctl cat practice --no-pager
```

A running program doesn't see new settings until it starts again:

```run
sudo systemctl restart practice
```

```run
ss -ltn | grep 9000
```

Now it says `127.0.0.1:9000` (again, give Python a second). The unit file itself didn't change.

```quiz
A unit sets `Environment=PORT=80` and a drop-in sets `Environment=PORT=8080`. Which value does the program get?
- [x] `8080`, because the drop-in is read after the unit file
- [ ] `80`, because the unit file always wins
- [ ] Both, and the program picks one
```

## nginx as a reverse proxy

Inside a `location`, `proxy_pass` sends the request on to the app. Write a practice site on port
8081 that does that:

```run
printf 'server {\n    listen 8081;\n\n    location / {\n        proxy_pass http://127.0.0.1:9000;\n        proxy_set_header Host $host;\n        proxy_set_header X-Real-IP $remote_addr;\n    }\n}\n' | sudo tee /etc/nginx/sites-available/practice-proxy
```

```run
sudo ln -s /etc/nginx/sites-available/practice-proxy /etc/nginx/sites-enabled/
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

(A reload takes a moment; if you get an old answer right after it, ask again.)

```run
curl -s http://localhost:8081/
```

The answer came from the Python app, through nginx. Now look at the app's own log:

```run
journalctl -u practice -n 3 --no-pager
```

The app thinks every visitor is `127.0.0.1`, because the one connecting to it is nginx. That's why
a proxy adds **headers** (extra lines in the request) that tell the app about the real visitor.

## The usual proxy headers

`proxy_set_header NAME VALUE;` adds a header to the request nginx sends to the app. Values starting
with `$` are filled in by nginx for each request. These four are standard:

| Header | What it tells the app |
|---|---|
| `Host $host` | The name the visitor asked for (without it, the app sees `127.0.0.1:9000`) |
| `X-Real-IP $remote_addr` | The visitor's IP address |
| `X-Forwarded-For $proxy_add_x_forwarded_for` | The chain of addresses the request came through |
| `X-Forwarded-Proto $scheme` | Whether the visitor used `http` or `https` |

Ubuntu ships these lines in a ready file; a site can use it with `include proxy_params;`:

```run
cat /etc/nginx/proxy_params
```

`sudo nginx -T` prints the **whole** configuration nginx uses, every file it reads, one after the
other. Pipe it into `grep` to see which headers are set:

```run
sudo nginx -T 2>/dev/null | grep proxy_set_header
```

One rule catches many people: `proxy_set_header` lines can sit in `http { … }`, `server { … }` or
`location { … }`, but a level that has **any** of its own **replaces** all the ones from outside.
With `include proxy_params;` in `server` and one `proxy_set_header` line in `location /`, requests
to `/` get only that one line. Keep all of them at one level. And `nginx -T` shows the files, not
what is running: after a change, test and reload.

```quiz
`server` has `include proxy_params;`, and `location /` has `proxy_set_header X-Real-IP $remote_addr;`. Which headers does a request to `/` get from these lines?
- [x] Only `X-Real-IP`
- [ ] All four from `proxy_params`, plus `X-Real-IP`
- [ ] None
> A level with its own proxy_set_header lines doesn't inherit any from the levels around it.
```

```quiz
Behind nginx, an app logs every visitor as `127.0.0.1`. What fixes that?
- [x] nginx sends the visitor's address in a header like `X-Real-IP`, and the app reads it
- [ ] The app listens on `0.0.0.0` instead
- [ ] nginx listens on a different port
```

## When the app is down

Stop the app and ask nginx again:

```run
sudo systemctl stop practice
```

```run
curl -i http://localhost:8081/
```

`502 Bad Gateway`: nginx is fine, but nothing answers behind it. Its relatives: `503 Service
Unavailable` (the app says it can't serve now) and `504 Gateway Timeout` (the app took too long).
During a deploy or a restart, visitors see these.

`error_page` swaps in your own page for these codes. The page must live in a folder `www-data` can
read, and `internal` means "only for error pages, not for visitors who type its address":

```nginx
error_page 502 503 504 /sorry.html;
location = /sorry.html {
    root /var/www/errors;
    internal;
}
```

Try it: a page, then the site file again with those lines added.

```run
sudo mkdir -p /var/www/errors
```

```run
echo '<h1>Back soon</h1>' | sudo tee /var/www/errors/sorry.html
```

```run
printf 'server {\n    listen 8081;\n\n    location / {\n        proxy_pass http://127.0.0.1:9000;\n        proxy_set_header Host $host;\n        proxy_set_header X-Real-IP $remote_addr;\n    }\n\n    error_page 502 503 504 /sorry.html;\n    location = /sorry.html {\n        root /var/www/errors;\n        internal;\n    }\n}\n' | sudo tee /etc/nginx/sites-available/practice-proxy
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

```run
curl -i http://localhost:8081/
```

Still `502` (so monitoring knows something is wrong), but with your page. Start the app again, give
it a second, and the real answer is back:

```run
sudo systemctl start practice
```

```run
curl -s http://localhost:8081/
```

```quiz
nginx answers `502 Bad Gateway`. What is the most likely cause?
- [x] The app behind nginx isn't running or isn't listening where `proxy_pass` points
- [ ] nginx itself is stopped
- [ ] The page doesn't exist
```

## Clean up

Remove the practice site and the practice app:

```run
sudo rm /etc/nginx/sites-enabled/practice-proxy /etc/nginx/sites-available/practice-proxy
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

```run
sudo systemctl stop practice
```

```run
sudo rm -r /etc/systemd/system/practice.service /etc/systemd/system/practice.service.d /srv/practice /var/www/errors
```

```run
sudo systemctl daemon-reload
```

## You're ready

The shop is a Java app: after a restart it needs 20-30 seconds before it answers, and nginx shows
`502` until then.

| Command | What it does |
|---|---|
| `sudo ss -ltnp` | Which addresses and ports programs listen on |
| `sudo systemctl edit NAME` | Creates or edits a drop-in for a unit |
| `systemctl cat NAME` | The unit and its drop-ins |
| `sudo systemctl daemon-reload && sudo systemctl restart NAME` | Applies changed unit settings |
| `proxy_pass http://127.0.0.1:PORT;` | Sends requests on to an app |
| `proxy_set_header NAME VALUE;` | Adds a header for the app |
| `error_page 502 503 504 /page.html;` | Your own page when the app is down |
| `sudo nginx -T` | The whole nginx configuration |

Press **Go to practice**.
