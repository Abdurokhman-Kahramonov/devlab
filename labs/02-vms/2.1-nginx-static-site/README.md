# Publish a static site with nginx

Acme Tea Co. rented a fresh server, `web1`, and their designer just sent the new website: four
files in `~/site-src` (`index.html`, `about.html`, `404.html`, `style.css`). The owner wants it
online before lunch. There is no web server on the machine yet.

A **static site** is a set of files that the web server sends as they are; no program builds the
pages.

## Your task
1. Install **nginx** (a popular web server), running now and at every boot.
2. Publish the site from `/var/www/acme`: a copy of the files in `~/site-src`, unchanged. Give it
   its own **server block** (a `server { … }` section of nginx's config that describes one site), and
   make it the **default site** on port 80: the one that answers whatever name or address a visitor
   uses.
3. A page that doesn't exist shows the site's own `404.html`, with the status `404 Not Found`.
4. Turn off the **stock site** (the "Welcome to nginx!" example that nginx installs).
5. Keep the site files safe: no file in `/var/www/acme` may be writable by every user.

## Done when
- nginx is enabled (starts at boot) and running, and `sudo nginx -t` finds no errors.
- `http://localhost/` and `http://localhost/about.html` give exactly `index.html` and `about.html`
  from `~/site-src`.
- `http://localhost/missing` answers with status 404 and exactly the content of `404.html`.
- The "Welcome to nginx" page is gone, whatever name or address is asked for.
- nginx serves the site from the folder `/var/www/acme`: a real folder of its own, not a link and
  not another folder mounted there. To test this, the check puts a small file there for a moment,
  fetches it over HTTP, and deletes it again.
- Nothing in `/var/www/acme` is world-writable.
- The site also works on web1's own network address (shown by `hostname -I`), not only on
  `localhost`.

## Commands you'll use
`sudo apt install nginx`, `ls -l /etc/nginx/sites-available /etc/nginx/sites-enabled`,
`sudo cp`, `sudo nano`, `sudo ln -s`, `sudo rm`, `sudo nginx -t`, `sudo systemctl reload nginx`,
`curl -i`, `hostname -I`.
