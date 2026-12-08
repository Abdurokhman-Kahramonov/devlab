# Two apps behind one nginx

Two teams finished their apps on the same day: a Go service and a small Python (Flask) site. Both
go on `web1`, behind the nginx that already runs there, each under its own name. Last month a test
server was taken over through an app that ran as root, so this time the rules are strict.

The apps are already on the machine, but nothing runs them yet:

- **go-hello**: the program `/opt/go-hello/go-hello`. It reads two **environment variables**
  (named settings a program gets when it starts): `PORT`, the port to listen on, and `HOST`, the
  address. An empty `HOST` means "every address".
- **py-hello**: the Flask app `/opt/py-hello/app.py` (the Flask object in it is called `app`).
  Flask apps are served by **gunicorn**, a server for Python web apps, which is installed:
  `gunicorn --chdir /opt/py-hello --bind ADDRESS:PORT app:app`.

Both answer `/` with `Hello from … on web1` and `/health` with `{"status":"UP"}`.

## Your task
1. Run go-hello as the systemd service `go-hello.service`, listening on `127.0.0.1:9001`, and
   py-hello (with gunicorn) as `py-hello.service`, listening on `127.0.0.1:9002`. Both start at
   boot.
2. Neither app runs as root.
3. When an app crashes, systemd starts it again by itself.
4. nginx on port 80 sends requests for the name `go.lab.internal` to go-hello and for
   `py.lab.internal` to py-hello. Each name gets its own **server block** (nginx picks the block
   whose `server_name` matches the `Host` header of the request; this is called a **virtual host**).
   A request for any other name must reach neither app.

Put `HOST` into the unit itself: a service doesn't get the variables of your shell, and without
`HOST` go-hello listens on every address.

There is no DNS for these names in this lab (lab 2.3 builds one). To test, tell curl which name to
send: `curl -H 'Host: go.lab.internal' http://127.0.0.1/`.

## Done when
- `go-hello.service` and `py-hello.service` are enabled (start at boot) and running.
- No process of either service runs as root.
- go-hello listens on `127.0.0.1:9001` only and py-hello on `127.0.0.1:9002` only. The check reads
  the listening sockets (`ss`) and tries both ports on web1's network address (the `inet` address
  of `eth0` or `ens3` in `ip -4 addr`), where they must not answer.
- `sudo nginx -t` finds no errors.
- Port 80 with `Host: go.lab.internal` answers `Hello from go-hello …`, and with
  `Host: py.lab.internal` answers `Hello from py-hello …`; `/health` answers `UP` through nginx for
  both names.
- Port 80 with any other name (the check makes one up, like `Host: other-123.lab.internal`) answers
  without reaching either app: no `Hello from go-hello` or `Hello from py-hello`.
- After `kill -9` of its main process, each app answers again within 15 seconds. The check does
  this to both apps; if one doesn't come back, the check starts it again afterwards.

## Commands you'll use
`sudo nano /etc/systemd/system/NAME.service`, `sudo systemctl daemon-reload`,
`sudo systemctl enable --now NAME`, `systemctl status NAME`, `journalctl -u NAME`,
`ps -o user,pid,cmd -C go-hello`, `sudo ss -ltnp`, `sudo nginx -t`,
`sudo systemctl reload nginx`, `curl -H 'Host: …'`, `sudo kill -9 PID`.
