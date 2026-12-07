When you open a website, your browser asks a **web server** for a page and the server sends a file
back. **nginx** (say "engine-x") is one of the most used web servers in the world. In this lesson
you install it, read how it is set up, and publish a small practice site on port 8081, so that
port 80 stays free for the real task.

Press **Run it** to try each command in the terminal on the right.

## Install nginx

Ubuntu installs software with `apt`. `-y` answers "yes" to the question it would ask:

```run
sudo apt install -y nginx
```

On Ubuntu, nginx starts right after it is installed, and it is set to start at every boot:

```run
systemctl status nginx --no-pager
```

Ask it for a page. `curl` prints what the server sends back; `head -n 5` keeps the first 5 lines:

```run
curl -s http://localhost/ | head -n 5
```

That is the **stock site**: an example page that says "Welcome to nginx!". It proves nginx works,
and on a real server you replace it.

```quiz
`systemctl status nginx` shows `enabled` and `active (running)`. What does that tell you?
- [x] nginx runs now and will start again after a reboot
- [ ] nginx is installed but not running
- [ ] nginx serves your own site
```

## Where nginx keeps its settings

All of nginx's configuration lives in `/etc/nginx`:

```run
ls /etc/nginx
```

On Ubuntu, each site is one file, and two folders decide which sites are on:

- `sites-available/`: every site file you have, on or off
- `sites-enabled/`: **links** to the site files that are on (a link is a pointer to another file)

```run
ls -l /etc/nginx/sites-available /etc/nginx/sites-enabled
```

The arrow `default -> /etc/nginx/sites-available/default` is the link. The main file,
`nginx.conf`, reads everything in `sites-enabled`:

```run
grep -n include /etc/nginx/nginx.conf
```

```quiz
How do you turn a site off, but keep its file for later?
- [x] Remove its link in `sites-enabled`
- [ ] Delete its file in `sites-available`
- [ ] Uninstall nginx
```

## A server block

Here is the stock site without its comment lines (`grep -v` hides lines that match):

```run
grep -v -e '^\s*#' -e '^\s*$' /etc/nginx/sites-available/default
```

A `server { … }` section is a **server block**: one site. Every line in it is a **directive**, a
setting that ends with `;`:

| Directive | What it does |
|---|---|
| `listen 80 default_server;` | The port; `default_server` makes this site answer any name it doesn't know |
| `root /var/www/html;` | The folder the files come from: `/about.html` is `/var/www/html/about.html` |
| `index index.html …;` | The file to send when someone asks for a folder, like `/` |
| `server_name _;` | The names this site answers to (`_` is a name that never matches) |
| `location / { … }` | Rules for the paths that start with `/` |
| `try_files $uri $uri/ =404;` | Send the file, or the folder's index, or else answer 404 |

```quiz
A site has `root /srv/shop;`. Which file does nginx send for `/img/logo.png`?
- [x] `/srv/shop/img/logo.png`
- [ ] `/srv/shop/logo.png`
- [ ] `/var/www/html/img/logo.png`
```

## A practice site

Websites usually live under `/var/www`. Make a folder and a page for the practice site:

```run
sudo mkdir -p /var/www/practice
```

```run
echo '<h1>Practice page</h1>' | sudo tee /var/www/practice/index.html
```

Now its site file. Site files belong to `root`, so `sudo tee` writes it (`printf` builds the lines,
`\n` is a new line). For your own sites an editor is easier: `sudo nano FILE`.

```run
printf 'server {\n    listen 8081;\n    root /var/www/practice;\n    index index.html;\n\n    location / {\n        try_files $uri $uri/ =404;\n    }\n}\n' | sudo tee /etc/nginx/sites-available/practice
```

## Turn it on: link, test, reload

Turn the site on by linking it into `sites-enabled` (`ln -s TARGET LINK` makes a link):

```run
sudo ln -s /etc/nginx/sites-available/practice /etc/nginx/sites-enabled/practice
```

Before nginx uses a changed config, **test** it. `nginx -t` checks every file and names the line of
any mistake:

```run
sudo nginx -t
```

Then **reload**: nginx reads the config again without dropping visitors (`restart` stops it first).
If the test failed, a reload keeps the old config running. A reload takes a moment: if you still
get the old answer right after it, wait a second and ask again.

```run
sudo systemctl reload nginx
```

```run
curl -s http://localhost:8081/
```

```quiz
You changed a site file. What is the safe order?
- [x] `sudo nginx -t`, then `sudo systemctl reload nginx`
- [ ] `sudo systemctl reload nginx`, then `sudo nginx -t`
- [ ] `sudo reboot`
```

## Your own "not found" page

`curl -i` also prints the **status line** and the headers. Ask for a page that doesn't exist:

```run
curl -i http://localhost:8081/nope
```

`404 Not Found`, with nginx's plain error page. The `error_page` directive swaps in your own page:
`error_page 404 /oops.html;` means "for a 404, send `/oops.html` instead". Create the page:

```run
echo '<h1>Nothing here, sorry</h1>' | sudo tee /var/www/practice/oops.html
```

and write the site file again, now with an `error_page` line:

```run
printf 'server {\n    listen 8081;\n    root /var/www/practice;\n    index index.html;\n    error_page 404 /oops.html;\n\n    location / {\n        try_files $uri $uri/ =404;\n    }\n}\n' | sudo tee /etc/nginx/sites-available/practice
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

```run
curl -i http://localhost:8081/nope
```

Your page, and the status is **still 404**. That matters: browsers, search engines and monitoring
tools read the status, not the words on the page.

```quiz
Why should a custom "not found" page still answer with status 404?
- [x] Programs like search engines and monitors read the status, not the page
- [ ] nginx can't send a custom page with status 200
- [ ] So that the page loads faster
```

## Who may read and change the files

nginx's **worker** processes, the ones that read your files, run as the user `www-data`, not as you:

```run
ps -o user,pid,cmd -C nginx
```

So `www-data` must be able to **read** the files. Your home folder is closed to other users
(`drwxr-x---`: the last three letters `---` mean "others: nothing"):

```run
ls -ld /home/learner
```

That's why a site in your home folder answers `403 Forbidden`, and why sites live in `/var/www`.
The opposite risk is files that **everyone** may change: a `w` in the last three letters, as in
`-rw-rw-rw-`. Then any user or hacked program on the machine can rewrite your site. Making things
"work" with `chmod 777` creates exactly that. `find … -perm -o+w` lists such files (no output is
good):

```run
find /var/www/practice -perm -o+w
```

`sudo chmod o-w FILE` takes the write right away from others. To copy a whole folder's files,
`sudo cp FROM/* TO/` does it.

```quiz
A file shows `-rw-rw-rw-`. Who may change it?
- [x] Every user on the machine
- [ ] Only its owner
- [ ] Only root
```

## Which address answers?

A machine has more than one address: `localhost` (`127.0.0.1`) is the machine talking to itself,
and its network address is the one other machines use. `hostname -I` prints the network address:

```run
hostname -I
```

Fetch the practice site through it (the part in `$( … )` is replaced by that address):

```run
curl -s http://$(hostname -I | awk '{print $1}'):8081/
```

It works because `listen 8081;` means "port 8081 on every address". `listen 127.0.0.1:8081;` would
answer only from the machine itself, which is useful for private things but not for a website.

When the name a visitor asks for (in the address bar) matches no site's `server_name`, nginx uses
the site marked `default_server` on that port. Visitors who type an IP address land there too.

```quiz
Two sites listen on port 80. A visitor opens `http://10.1.2.3/`, and no `server_name` matches. Which site answers?
- [x] The one with `listen 80 default_server;`
- [ ] Both, one after the other
- [ ] None: nginx answers 404
```

## Clean up

Turn the practice site off and remove it, so only your real work remains:

```run
sudo rm /etc/nginx/sites-enabled/practice /etc/nginx/sites-available/practice
```

```run
sudo rm -r /var/www/practice
```

```run
sudo nginx -t && sudo systemctl reload nginx
```

## You're ready

| Command | What it does |
|---|---|
| `sudo apt install -y nginx` | Installs nginx (it starts by itself) |
| `ls -l /etc/nginx/sites-enabled` | Which sites are on |
| `sudo nano /etc/nginx/sites-available/NAME` | Creates or edits a site file |
| `sudo ln -s /etc/nginx/sites-available/NAME /etc/nginx/sites-enabled/` | Turns a site on |
| `sudo rm /etc/nginx/sites-enabled/NAME` | Turns a site off (the file stays) |
| `sudo nginx -t && sudo systemctl reload nginx` | Tests, then applies the config |
| `curl -i http://localhost/PATH` | Status line, headers and page |
| `hostname -I` | This machine's network address |

Press **Go to practice**.
