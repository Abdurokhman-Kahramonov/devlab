"""WSGI entry point for gunicorn: `gunicorn blogsite.wsgi -b 0.0.0.0:8000`."""

import os

from django.core.wsgi import get_wsgi_application

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "blogsite.settings")

application = get_wsgi_application()
