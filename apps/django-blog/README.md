# django-blog

A tiny Django 5.2 LTS blog for the Module 3 labs (D29): one model (`Post`), a list page, a detail
page, the admin and a `/health` endpoint. Lab VMs get it as `django-blog.tar.gz` from the pinned
`apps-v0.3.0` release (SHA-256 checked); learners containerize it in lab 3.3 and speed up its
build in 3.6. There is no Dockerfile here on purpose: writing it is the lesson.

## Settings (environment only)

| Variable | Default | Meaning |
|---|---|---|
| `SECRET_KEY` | none: required | Django's signing key. Missing → the app refuses to start. |
| `DEBUG` | off | `1`/`true`/`yes`/`on` turns debug pages on. Never on a server. |
| `ALLOWED_HOSTS` | `*` | Comma-separated host names. `*` is for throwaway lab VMs only. |
| `DATA_DIR` | `./data` | Folder of the SQLite file `db.sqlite3`. Put it on a volume. |

## Run

```
pip install --require-hashes -r requirements.txt
export SECRET_KEY=change-me DATA_DIR=/tmp/blog-data
python manage.py migrate           # creates the tables and three seed posts
gunicorn blogsite.wsgi -b 0.0.0.0:8000
```

- `/`: the posts, `/posts/<slug>/`: one post, `/admin/`: the admin
  (`python manage.py createsuperuser` first; unstyled under gunicorn, see `settings.py`).
- `/health`: `200 {"status": "UP", ...}` when the database answers and is migrated, else `503`.

## Test

```
SECRET_KEY=test python manage.py test
```
