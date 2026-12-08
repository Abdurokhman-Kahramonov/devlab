A real server rarely runs just one app. Each app gets its own port on `127.0.0.1`, systemd keeps
it running, and one nginx on port 80 sends each visitor to the right app by the **name** they asked
for. In this lesson you run a practice app as a safe service, watch systemd bring it back after a
crash, try gunicorn, and give two sites their own names on port 8081.

Press **Run it** to try each command in the terminal on the right.

## Two apps, one machine

The two apps of the task are already here:

```run
ls -l /opt/go-hello /opt/py-hello
```

`go-hello` is one program file, built from Go. The Python app is a short Flask file; look for the
line `app = Flask(…)`, because gunicorn needs that name later:

```run
cat /opt/py-hello/app.py
```

Both answer on a port of their own. Two programs can't listen on the same address and port, so on
one machine every app gets a different port, and nginx sits in front of them on port 80.

## Settings from the environment

go-hello reads its address and port from **environment variables**: named settings a program gets
from whoever starts it. Typed before a command, `NAME=value` sets one for that command only.
`timeout 3` stops the program after 3 seconds:

```run
HOST=127.0.0.1 PORT=9101 timeout 3 /opt/go-hello/go-hello
```

It printed `listening on 127.0.0.1:9101`. Now without `HOST`:

```run
PORT=9101 timeout 3 /opt/go-hello/go-hello
```

`listening on :9101`: no address means **every** address, so the whole network could reach it.

A service started by systemd doesn't get the variables of your shell. It gets only what its unit
sets, with lines like `Environment=HOST=127.0.0.1`. Always set them in the unit, never rely on
whatever happens to be set where you tested.

```quiz
A unit starts go-hello with `Environment=PORT=9001` and no `HOST`. Where does it listen?
- [x] On port 9001 of every address
- [ ] On 127.0.0.1:9001 only
- [ ] It doesn't start without HOST
> An empty HOST means every address. Set HOST=127.0.0.1 in the unit to keep the app private.
```

## A service that isn't root

A program runs with the rights of its user. If someone breaks into an app that runs as **root**,
they own the whole machine; as a user with no rights, they get very little. Two ways to give a
service its own user:

| Option | What it does |
|---|---|
| `User=NAME` | Runs as an existing user, for example one made with `sudo useradd --system --no-create-home --shell /usr/sbin/nologin NAME` |
| `DynamicUser=yes` | systemd makes a throwaway user (named after the unit) while the service runs |

Here is a practice app: Python's built-in web server, serving one page from `/srv/practice`.

```run
sudo mkdir -p /srv/practice
```

```run
echo 'Hello from the practice app' | sudo tee /srv/practice/index.html
```

Its unit uses `DynamicUser=yes`, listens on `127.0.0.1` only, and has two new lines:
`Restart=on-failure` (start it again when it crashes) and `RestartSec=1` (after one second):

```run
printf '[Unit]\nDescription=Practice app\n\n[Service]\nExecStart=/usr/bin/python3 -m http.server 9101 --bind 127.0.0.1 --directory /srv/practice\nDynamicUser=yes\nRestart=on-failure\nRestartSec=1\n\n[Install]\nWantedBy=multi-user.target\n' | sudo tee /etc/systemd/system/practice.service
```

`[Install]` with `WantedBy=multi-user.target` is what `enable` needs to start it at boot.
`enable --now` enables it and starts it in one go:

```run
sudo systemctl daemon-reload && sudo systemctl enable --now practice
```

Which user runs it? `ps -o user,pid,cmd -C NAME` lists the processes with that program name:

```run
ps -o user,pid,cmd -C python3
```

The user is `practice`, made up by systemd, not `root`. And the address (Python needs a second
to start; if nothing shows, run it again):

```run
sudo ss -ltnp | grep 9101
```

```quiz
Why should a web app not run as root?
- [x] Someone who breaks into the app gets only that user's rights, not the whole machine
- [ ] Root can't open network ports
- [ ] Apps run faster as other users
```

## Back after a crash

`systemctl show -p MainPID --value NAME` prints the service's main process ID:

```run
systemctl show -p MainPID --value practice
```

`kill -9` ends a process at once, with no chance to clean up: what a crash looks like from the
outside. Kill the main process:

```run
sudo kill -9 $(systemctl show -p MainPID --value practice)
```

```run
systemctl status practice --no-pager
```

If it says `activating (auto-restart)`, systemd is waiting the one second; run the command again.
Then it is `active (running)` with a **new** PID, and the log lines below show the restart.
Without a `Restart=` line, it would have stayed dead until someone noticed.

```quiz
A unit has no `Restart=` line, and its program is killed with `kill -9`. What happens?
- [x] The service stays stopped (failed) until someone starts it
- [ ] systemd starts it again after a second
- [ ] systemd restarts the whole machine
```

## gunicorn serves Python apps

Flask apps aren't run with `python3 app.py` on a server. A **WSGI server** such as gunicorn loads
the app and handles the connections. You tell it where the app is:

| Part | What it does |
|---|---|
| `--chdir /opt/py-hello` | Go to this folder first, so Python finds `app.py` |
| `--bind 127.0.0.1:9102` | The address and port to listen on |
| `app:app` | The file (`app.py`, without `.py`), then the variable inside it (`app = Flask(…)`) |

Try it without writing a unit: `systemd-run` starts a command as a temporary service:

```run
sudo systemd-run --unit=try-gunicorn -p DynamicUser=yes /usr/bin/gunicorn --chdir /opt/py-hello --bind 127.0.0.1:9102 app:app
```

gunicorn needs a second or two. Then:

```run
curl -s http://127.0.0.1:9102/
```

Its log is where gunicorn reports problems, like a wrong `app:app` part:

```run
journalctl -u try-gunicorn -n 5 --no-pager
```

A temporary service is gone once it stops:

```run
sudo systemctl stop try-gunicorn
```

```quiz
The file is `/srv/blog/main.py` and it contains `site = Flask(__name__)`. What does gunicorn need?
- [x] `--chdir /srv/blog` and `main:site`
- [ ] `--chdir /srv/blog` and `site:main`
- [ ] `main.py`
```

## One nginx, many names

Every request carries a **Host** header: the name the visitor typed. nginx compares it with the
`server_name` of each server block on that port and uses the one that matches. If none matches, the
block marked `default_server` answers (or the first one). Two names on one port are two
**virtual hosts**.

A practice config on port 8081: `red.practice.test` answers with a short text (`return`), and
`blue.practice.test` passes requests to the practice app:

```run
printf 'server {\n    listen 8081 default_server;\n    server_name red.practice.test;\n    return 200 "red site\\n";\n}\n\nserver {\n    listen 8081;\n    server_name blue.practice.test;\n\n    location / {\n        proxy_pass http://127.0.0.1:9101;\n        include proxy_params;\n    }\n}\n' | sudo tee /etc/nginx/sites-available/practice-names
```

```run
sudo ln -s /etc/nginx/sites-available/practice-names /etc/nginx/sites-enabled/
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

There is no DNS for these names, so tell curl which name to send with `-H 'Host: …'`. The
connection still goes to `127.0.0.1`, but nginx sees the name:

```run
curl -s -H 'Host: red.practice.test' http://127.0.0.1:8081/
```

```run
curl -s -H 'Host: blue.practice.test' http://127.0.0.1:8081/
```

Same address, same port, two different answers. Now a typo in the name:

```run
curl -s -H 'Host: blu.practice.test' http://127.0.0.1:8081/
```

`red site`: no block claimed `blu.practice.test`, so the default one answered. A typo in a
`server_name` looks the same from outside: the request lands on the wrong site, without any error.
And if no block is marked `default_server`, the first one nginx read gets every unknown name. On
port 80 the stock site is the default; remove it without adding a catch-all of your own (a
`default_server` block that answers `return 404;`), and the first app's site answers for any name.

```quiz
Port 80 has the stock site (`default_server`) and a block with `server_name go.lab.intenral;`. A request asks for `go.lab.internal`. What answers?
- [x] The stock site, because no `server_name` is exactly `go.lab.internal`
- [ ] The go block, because the name is close enough
- [ ] nginx refuses to start
```

## Clean up

Remove the practice site, the practice service and its files:

```run
sudo rm /etc/nginx/sites-enabled/practice-names /etc/nginx/sites-available/practice-names
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

```run
sudo systemctl disable --now practice
```

```run
sudo rm -r /etc/systemd/system/practice.service /srv/practice
```

```run
sudo systemctl daemon-reload
```

## You're ready

| Command | What it does |
|---|---|
| `Environment=NAME=value` | Sets a variable for the service's program |
| `User=NAME` / `DynamicUser=yes` | Runs the service as a user that isn't root |
| `Restart=on-failure` | Starts the service again after a crash |
| `sudo systemctl enable --now NAME` | Starts a service now and at every boot |
| `ps -o user,pid,cmd -C NAME` | Which user runs a program |
| `gunicorn --chdir DIR --bind ADDR:PORT file:variable` | Serves a Python web app |
| `server_name NAME;` | The name a server block answers to |
| `curl -H 'Host: NAME' http://127.0.0.1/` | Asks nginx for a site by name |

Press **Go to practice**.
