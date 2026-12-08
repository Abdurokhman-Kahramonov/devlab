# A load balancer that fails over fast

The hello site got popular, and one server isn't enough any more. A second one, `web2`, was set up
yesterday, but nobody switched its app on. Last month a server didn't crash cleanly: its network
card hung and it stopped answering at all. The old proxy waited a full minute on it for every
other visitor. This time a broken server must cost visitors almost nothing.

This lab has three machines, each with its own terminal tab:

- **web1** and **web2** run (or will run) **go-hello** as `go-hello.service` on port 8080. It answers
  `/` with `Hello from go-hello on web1` (or `web2`), so you can always see which server answered.
  On web1 it runs; on web2 it is installed but not enabled and not running.
- **lb** runs nginx with its stock site. It will be the **load balancer**: the one address visitors
  use, which passes each request on to one of the servers behind it (the **backends**).

lb finds the other machines by name (`web1`, `web2`): devlab writes their addresses into lb's
`/etc/hosts`.

## Your task
1. On **web2**, start go-hello and make it start at boot.
2. On **lb**, make nginx spread requests over web1 and web2 (an `upstream` group). Your site is the
   default site for port 80: `http://LB_ADDRESS/` (the **Open the site** button) shows the app, not
   the stock page.
3. When one backend **refuses** connections (its app is down), visitors still get an answer from the
   other one.
4. When one backend goes **silent** (packets to it are lost and nothing answers, not even "no"),
   no visitor waits 3 seconds or more.
5. When the broken backend is back, it gets requests again within 30 seconds.

## Done when
On **web1** and **web2**: `go-hello.service` is enabled (starts at boot) and running, and answers on
the machine's own network address, port 8080.

On **lb**, judged from requests to lb's own address (`ip -4 addr`), like a visitor's:

- `nginx` runs and `sudo nginx -t` finds no errors.
- 20 requests in a row all get an answer from go-hello, and both web1 and web2 answer some of them.
- The check makes lb's firewall refuse every connection to web1 (`iptables … -j REJECT`): 10 of 10
  requests still get an answer.
- The check lifts that block: web1 gets requests again within 30 seconds.
- The check makes lb's firewall silently drop everything to web1 (`iptables … -j DROP`): 10 of 10
  requests get an answer, and each one takes less than 3 seconds.

The check removes its firewall rules at the end (and waits until web1 is in use again), so you can
click Check again.

If your computer restarts, the machines can get new addresses. devlab updates `/etc/hosts` at
Start, but nginx looked the names up when it started: run `sudo systemctl reload nginx` on lb.

## Commands you'll use
`sudo systemctl enable --now go-hello` (on web2), `curl http://web2:8080/`, `getent hosts web1`,
`sudo nano /etc/nginx/sites-available/NAME`, `sudo ln -s`, `sudo nginx -t`,
`sudo systemctl reload nginx`, `for i in $(seq 6); do curl -s http://localhost/; done`,
`curl -s -o /dev/null -w '%{time_total}\n' http://localhost/`, `sudo iptables -I OUTPUT …`,
`sudo iptables -D OUTPUT …`, `sudo tail /var/log/nginx/error.log`.
