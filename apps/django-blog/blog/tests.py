"""Tests for django-blog (D29). Run: SECRET_KEY=test python manage.py test"""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from unittest import mock

from django.db import OperationalError
from django.test import SimpleTestCase, TestCase

from .models import Post

APP_DIR = Path(__file__).resolve().parent.parent
SEED_SLUGS = {"hello-containers", "twelve-factor-config", "migrations-at-start"}


class ViewTests(TestCase):
    def test_list_shows_the_three_seed_posts(self):
        response = self.client.get("/")
        self.assertEqual(response.status_code, 200)
        self.assertEqual({p.slug for p in response.context["posts"]}, SEED_SLUGS)
        self.assertContains(response, "Hello, containers")

    def test_detail_by_slug(self):
        response = self.client.get("/posts/hello-containers/")
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "<h1>Hello, containers</h1>", html=True)

    def test_unknown_slug_is_404(self):
        self.assertEqual(self.client.get("/posts/no-such-post/").status_code, 404)

    def test_new_post_is_listed_first(self):
        Post.objects.create(title="Newest", slug="newest", body="text")
        response = self.client.get("/")
        self.assertEqual(response.context["posts"][0].slug, "newest")

    def test_404_has_no_debug_page_when_debug_is_off(self):
        response = self.client.get("/made-up-url")
        self.assertEqual(response.status_code, 404)
        self.assertNotIn(b"URLconf", response.content)


class HealthTests(TestCase):
    def test_up_when_the_database_answers(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(json.loads(response.content)["status"], "UP")

    def test_503_when_the_database_fails(self):
        with mock.patch.object(Post.objects, "count", side_effect=OperationalError("unable to open database file")):
            response = self.client.get("/health")
        self.assertEqual(response.status_code, 503)
        self.assertEqual(json.loads(response.content)["status"], "DOWN")


def load_settings(env):
    """Imports the settings in a fresh Python with exactly `env` (plus PATH), returns them or the error."""
    code = (
        "import json, django; from django.conf import settings; django.setup(); "
        "print(json.dumps({'DEBUG': settings.DEBUG, 'ALLOWED_HOSTS': settings.ALLOWED_HOSTS, "
        "'DB': str(settings.DATABASES['default']['NAME'])}))"
    )
    base = {k: v for k, v in os.environ.items() if k in ("PATH", "SYSTEMROOT", "PYTHONPATH")}
    return subprocess.run(
        [sys.executable, "-c", code],
        cwd=APP_DIR,
        env={**base, "DJANGO_SETTINGS_MODULE": "blogsite.settings", **env},
        capture_output=True,
        text=True,
        timeout=60,
    )


class SettingsTests(SimpleTestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.data_dir = Path(tmp.name) / "blog-data"

    def test_missing_secret_key_stops_the_start_with_a_clear_message(self):
        result = load_settings({"DATA_DIR": str(self.data_dir)})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SECRET_KEY is not set", result.stderr)

    def test_debug_is_off_unless_turned_on(self):
        for value, expected in [(None, False), ("", False), ("0", False), ("false", False), ("1", True), ("True", True)]:
            env = {"SECRET_KEY": "k", "DATA_DIR": str(self.data_dir)}
            if value is not None:
                env["DEBUG"] = value
            with self.subTest(DEBUG=value):
                result = load_settings(env)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIs(json.loads(result.stdout)["DEBUG"], expected)

    def test_data_dir_decides_the_sqlite_path_and_is_created(self):
        result = load_settings({"SECRET_KEY": "k", "DATA_DIR": str(self.data_dir)})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(Path(json.loads(result.stdout)["DB"]), (self.data_dir / "db.sqlite3").resolve())
        self.assertTrue(self.data_dir.is_dir())

    def test_allowed_hosts_from_the_environment(self):
        result = load_settings({"SECRET_KEY": "k", "DATA_DIR": str(self.data_dir), "ALLOWED_HOSTS": "a.test, b.test"})
        self.assertEqual(json.loads(result.stdout)["ALLOWED_HOSTS"], ["a.test", "b.test"])
        result = load_settings({"SECRET_KEY": "k", "DATA_DIR": str(self.data_dir)})
        self.assertEqual(json.loads(result.stdout)["ALLOWED_HOSTS"], ["*"])
