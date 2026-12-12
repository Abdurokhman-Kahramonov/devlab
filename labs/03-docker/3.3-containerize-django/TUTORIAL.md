Packaging a Python web app is a little different from a Java jar: the image needs the right
Python, the packages from `requirements.txt`, the code, and a start command that prepares the
database before the server starts. Secrets and local files must stay out. In this lesson you build
a tiny practice app in `~/pyapp`; the blog is your task afterwards.

Press **Run it** to try each command in the terminal on the right.

## Python images

`python:3.13-slim` is Debian with Python 3.13 and little else ("slim"). It is on the VM:

```run
docker run --rm python:3.13-slim python --version
```

Make the practice app: a script that greets and uses one package from PyPI, `sqlparse`:

```run
mkdir -p ~/pyapp && cd ~/pyapp
```

```run
printf 'import os, sqlparse\nprint(os.environ.get("GREETING", "hello"), "- sqlparse", sqlparse.__version__)\n' > ~/pyapp/app.py
```

```run
printf 'sqlparse==0.6.1\n' > ~/pyapp/requirements.txt
```

```quiz
What does "slim" mean in `python:3.13-slim`?
- [x] A smaller image: Python and the basics, without compilers and extra tools
- [ ] A Python that runs faster
- [ ] An image without Python
```

## Install packages while building

`pip install` runs in a `RUN` step, so the packages become part of the image. `--no-cache-dir`
keeps pip's download cache out of the image (it would only add size). Copy `requirements.txt`
first and the code after: then a code change doesn't reinstall the packages (lab 3.6 is all about
this).

```run
printf 'FROM python:3.13-slim\nWORKDIR /app\nCOPY requirements.txt .\nRUN pip install --no-cache-dir -r requirements.txt\nCOPY . .\nCMD ["python", "app.py"]\n' > ~/pyapp/Dockerfile
```

```run
docker build -t pyapp:1 ~/pyapp
```

```run
docker run --rm pyapp:1
```

A `requirements.txt` with `--hash=sha256:…` lines (like the blog's) makes pip refuse any download
whose content differs from what was pinned: the same packages on every build.

```quiz
Why `pip install --no-cache-dir` in a Dockerfile?
- [x] pip's download cache would stay in the image and only make it bigger
- [ ] Without it pip can't reach PyPI
- [ ] It installs the packages for root only
```

## Settings from the environment

The app reads `GREETING` from its environment. `-e` sets a variable for one container,
`--env-file` reads `KEY=value` lines from a file:

```run
docker run --rm -e GREETING=salom pyapp:1
```

```run
printf 'GREETING=from a file\n' > ~/pyapp/.env
```

```run
docker run --rm --env-file ~/pyapp/.env pyapp:1
```

Secrets go in the same way, at run time. Never put them in the Dockerfile: `ENV` and `ARG` values
are stored in the image, and anyone who has the image can read them:

```run
printf 'FROM pyapp:1\nENV API_TOKEN=do-not-do-this\n' > ~/pyapp/Dockerfile.bad
```

```run
docker build -t pyapp:bad -f ~/pyapp/Dockerfile.bad ~/pyapp
```

```run
docker history --no-trunc --format '{{.CreatedBy}}' pyapp:bad | head -n 3
```

```run
docker image inspect -f '{{json .Config.Env}}' pyapp:bad
```

```quiz
Where should a `SECRET_KEY` come from?
- [x] The environment at run time, e.g. `--env-file .env`
- [ ] `ENV SECRET_KEY=…` in the Dockerfile
- [ ] A file copied into the image
> Whatever is in the image travels with it: every registry, every machine, `docker history`.
```

## What COPY . . takes along

You just wrote `.env` into `~/pyapp`, and `COPY . .` copies **everything** in the build context.
Rebuild and look inside:

```run
docker build -q -t pyapp:1 ~/pyapp
```

```run
docker run --rm pyapp:1 ls -la /app
```

The secret file is in the image. A **`.dockerignore`** file next to the Dockerfile lists what the
build must never see, one pattern per line:

```run
printf '.env\n*.sqlite3\n__pycache__/\n' > ~/pyapp/.dockerignore
```

```run
docker build -q -t pyapp:1 ~/pyapp
```

```run
docker run --rm pyapp:1 ls -la /app
```

```quiz
`.env` sits next to your Dockerfile and the Dockerfile has `COPY . .`. How do you keep it out of the image?
- [x] List `.env` in `.dockerignore`
- [ ] Delete it after the build with `RUN rm .env`
- [ ] Nothing: Docker skips files starting with a dot
> `RUN rm` removes it only from the last layer; the layer from `COPY` still holds it.
```

## Prepare, then exec the server

A web app often has to do something before the server starts: the blog must create or update its
tables (`python manage.py migrate`). A tiny **entrypoint script** does that and then **`exec`s**
the server. `exec` replaces the shell with the server, so the server becomes PID 1 and receives
`docker stop`'s signal (lab 3.2).

```run
printf '#!/bin/sh\nset -e\necho "preparing..."\nexec python app.py\n' > ~/pyapp/start.sh
```

```run
chmod 755 ~/pyapp/start.sh
```

```run
docker build -q -t pyapp:1 ~/pyapp
```

```run
docker run --rm --entrypoint /app/start.sh pyapp:1
```

Without `exec`, the shell would stay PID 1 and python would be its child. See it with a tiny
program that prints PID 1's command line (from `/proc/1/cmdline`; slim images have no `ps`),
started once with `exec` and once without:

```run
printf 'print("PID 1 is:", open("/proc/1/cmdline").read().replace(chr(0), " "))\n' > ~/pyapp/pid1.py
```

```run
printf '#!/bin/sh\nexec python pid1.py\n' > ~/pyapp/with-exec.sh && printf '#!/bin/sh\npython pid1.py\n' > ~/pyapp/no-exec.sh && chmod 755 ~/pyapp/with-exec.sh ~/pyapp/no-exec.sh
```

```run
docker build -q -t pyapp:1 ~/pyapp
```

```run
docker run --rm --entrypoint /app/with-exec.sh pyapp:1
```

```run
docker run --rm --entrypoint /app/no-exec.sh pyapp:1
```

With `exec`, PID 1 is python itself; without it, PID 1 is `/bin/sh /app/no-exec.sh`: that's
what a missing `exec` looks like.

For Django, the server is **gunicorn**: `gunicorn blogsite.wsgi --bind 0.0.0.0:8000`. Django's
`manage.py runserver` is a development server: single-threaded, and not meant for real traffic.

```quiz
An entrypoint script ends with `gunicorn app.wsgi --bind 0.0.0.0:8000` (no `exec`). What is PID 1?
- [x] The shell running the script
- [ ] gunicorn
- [ ] python
```

## Data on a volume, owned by the right user

The blog keeps its SQLite database in `DATA_DIR`. If that folder is inside the container, the data
dies with the container; on a **volume** it survives. One trap: an image that runs as a normal
user can't write to a folder that belongs to root. Try it with user ID 1000 on a fresh volume:

```run
docker run --rm --user 1000 -v pyapp-data:/data python:3.13-slim touch /data/test
```

Permission denied: a new volume copies the owner of the folder from the image, and in this image
`/data` doesn't exist, so Docker creates it for root. The fix belongs in the Dockerfile: create the
folder and give it to the app's user **before** `USER`, for example
`RUN useradd --system --no-create-home app && mkdir /data && chown app /data`.

```run
printf 'FROM pyapp:1\nRUN useradd --system --no-create-home app && mkdir /data && chown app /data\nUSER app\n' > ~/pyapp/Dockerfile.user
```

```run
docker build -q -t pyapp:2 -f ~/pyapp/Dockerfile.user ~/pyapp
```

```run
docker run --rm -v pyapp-data2:/data --entrypoint touch pyapp:2 /data/test
```

```run
docker run --rm -v pyapp-data2:/data --entrypoint ls pyapp:2 -l /data
```

```quiz
A non-root app gets "Permission denied" writing to its new volume at `/data`. What fixes it?
- [x] `RUN mkdir /data && chown <app user> /data` in the Dockerfile, before `USER`
- [ ] Running the container with `--privileged`
- [ ] `chmod 777` on the VM's home folder
```

## Clean up

```run
docker image rm pyapp:1 pyapp:2 pyapp:bad
```

```run
docker volume rm pyapp-data pyapp-data2
```

```run
cd ~ && rm -rf ~/pyapp
```

Now open **Practice** and containerize the blog.
