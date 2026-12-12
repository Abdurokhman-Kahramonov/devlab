"""Settings for the django-blog demo app (D29).

Everything that differs between machines comes from the environment, never from this file, so the
same code runs on a laptop, in a container and on a server (the twelve-factor way):

  SECRET_KEY     required; the app refuses to start without it
  DEBUG          "1"/"true"/"yes"/"on" turns debug pages on; anything else (or unset) = off
  ALLOWED_HOSTS  comma-separated host names; default "*"
  DATA_DIR       folder for the SQLite file db.sqlite3; default ./data next to manage.py
"""

import os
from pathlib import Path

from django.core.exceptions import ImproperlyConfigured

BASE_DIR = Path(__file__).resolve().parent.parent

SECRET_KEY = os.environ.get("SECRET_KEY", "")
if not SECRET_KEY:
    raise ImproperlyConfigured(
        "SECRET_KEY is not set. Pass it in the environment, e.g. "
        "`docker run --env-file .env ...` or `export SECRET_KEY=...`; never write it into the code "
        "or the image."
    )

DEBUG = os.environ.get("DEBUG", "").strip().lower() in {"1", "true", "yes", "on"}

# "*" accepts any Host header. Fine for a throwaway lab VM whose address changes; a real site lists
# its own names here (ALLOWED_HOSTS=blog.example.com).
ALLOWED_HOSTS = [h.strip() for h in os.environ.get("ALLOWED_HOSTS", "*").split(",") if h.strip()]

DATA_DIR = Path(os.environ.get("DATA_DIR", BASE_DIR / "data")).resolve()
# SQLite can create the database file but not its folder. Done here so a fresh volume works without
# an extra step; if the folder can't be created (wrong owner), the error says which path.
DATA_DIR.mkdir(parents=True, exist_ok=True)

INSTALLED_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "blog",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "blogsite.urls"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

WSGI_APPLICATION = "blogsite.wsgi.application"

DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.sqlite3",
        "NAME": DATA_DIR / "db.sqlite3",
    }
}

AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {"NAME": "django.contrib.auth.password_validation.MinimumLengthValidator"},
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

LANGUAGE_CODE = "en-us"
TIME_ZONE = "UTC"
USE_I18N = True
USE_TZ = True

# The admin's CSS is served by `runserver` only (DEBUG on). Under gunicorn the admin works but is
# unstyled; serving static files is a later lesson (nginx in front, or `collectstatic`).
STATIC_URL = "static/"

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# Log to stdout/stderr only: in a container, `docker logs` is where logs belong.
LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "handlers": {"console": {"class": "logging.StreamHandler"}},
    "root": {"handlers": ["console"], "level": "INFO"},
}
