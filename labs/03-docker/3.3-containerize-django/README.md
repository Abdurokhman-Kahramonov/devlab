# Containerize a Django app

The blog team wants their Django app, **django-blog**, in a container. The code is in `~/blog`
(`manage.py`, `blogsite/`, `blog/`, `requirements.txt` with pinned versions and hashes). The
developer also left two things there that must **never** go into an image: `.env` (it holds the
`SECRET_KEY`) and `db.sqlite3` (their local database).

The app reads its settings from the environment: `SECRET_KEY` (required), `DEBUG` (off unless
set), `DATA_DIR` (folder of its SQLite database). Its tables are created by
`python manage.py migrate`; it is served by **gunicorn** with `gunicorn blogsite.wsgi`, and
`/health` answers 200 once the database works.

## Your task
1. Write `~/blog/Dockerfile`:
   - based on `python:3.13-slim` (on the VM);
   - the code in `/app` (`WORKDIR /app`), packages installed with
     `pip install --no-cache-dir -r requirements.txt`;
   - `DATA_DIR=/data`, and `/data` writable by the app's user;
   - runs as a **user of its own**, not root;
   - every start first runs `python manage.py migrate`, then **`exec gunicorn`** on port **8000**
     (a small entrypoint script is the usual way);
   - no secret in the Dockerfile.
2. Keep `.env` and `db.sqlite3` out of the image (`.dockerignore`).
3. Build **`blog:1.0`** and run it as container **`blog`**: port **8000** of the VM, the named volume
   **`blog-data`** at `/data`, the `SECRET_KEY` from `~/blog/.env` (`--env-file`).

## Done when
- `blog:1.0` exists, is built FROM `python:3.13-slim` and runs as a user other than root.
- No `SECRET_KEY` in the image's environment or build steps (`docker history`), and no `.env` or
  `db.sqlite3` anywhere in its files.
- A **new** container that the check starts from `blog:1.0`, with only a fresh volume at `/data`
  and a random `SECRET_KEY`, is healthy within 60 seconds (so the migrations run by themselves).
- In it, gunicorn is PID 1 (not `runserver`, not a shell), and a made-up URL gives a 404 without
  Django's yellow debug page.
- A post the check saves in that container is still there in a **second** new container on the
  same volume.
- Your container `blog` runs from `blog:1.0` with `blog-data` at `/data`, and
  `http://<VM address>:8000/` lists the posts.

## Commands you'll use
`nano`, `cat ~/blog/requirements.txt`, `docker build -t blog:1.0 ~/blog`, `docker history`,
`docker run --rm -it blog:1.0 sh`, `docker run -d --name blog -p … -v … --env-file …`,
`docker logs blog`, `docker exec`, `curl`.
