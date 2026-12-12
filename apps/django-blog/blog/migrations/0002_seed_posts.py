"""Three starter posts, so a fresh database shows something (and the labs can check for them)."""

from django.db import migrations

SEED_POSTS = [
    (
        "hello-containers",
        "Hello, containers",
        "This blog runs from a container image. The code is baked into the image; the posts live "
        "in a SQLite file under DATA_DIR, which belongs on a volume so they survive a new container.",
    ),
    (
        "twelve-factor-config",
        "Config comes from the environment",
        "SECRET_KEY, DEBUG, ALLOWED_HOSTS and DATA_DIR are read from environment variables. The "
        "same image runs everywhere; only the environment changes. Secrets never go into the image.",
    ),
    (
        "migrations-at-start",
        "Migrations at start",
        "A new, empty volume has no tables. Running `manage.py migrate` before gunicorn starts "
        "creates them (and these three posts), so the first request already works.",
    ),
]


def add_posts(apps, schema_editor):
    Post = apps.get_model("blog", "Post")
    for slug, title, body in SEED_POSTS:
        Post.objects.get_or_create(slug=slug, defaults={"title": title, "body": body})


def remove_posts(apps, schema_editor):
    Post = apps.get_model("blog", "Post")
    Post.objects.filter(slug__in=[slug for slug, _, _ in SEED_POSTS]).delete()


class Migration(migrations.Migration):
    dependencies = [("blog", "0001_initial")]

    operations = [migrations.RunPython(add_posts, remove_posts)]
