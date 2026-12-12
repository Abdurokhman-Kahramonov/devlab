import logging

from django.db import DatabaseError
from django.http import JsonResponse
from django.shortcuts import get_object_or_404, render

from .models import Post

log = logging.getLogger(__name__)


def post_list(request):
    return render(request, "blog/post_list.html", {"posts": Post.objects.all()})


def post_detail(request, slug):
    post = get_object_or_404(Post, slug=slug)
    return render(request, "blog/post_detail.html", {"post": post})


def health(request):
    """200 when the database answers and is migrated, else 503 (for healthchecks and load balancers).

    Reading the posts table proves more than opening the file: a database that was never migrated
    (no `manage.py migrate` at start) fails here too.
    """
    try:
        posts = Post.objects.count()
    except DatabaseError as e:
        log.warning("health check failed: %s", e)
        return JsonResponse({"status": "DOWN", "database": "unavailable"}, status=503)
    return JsonResponse({"status": "UP", "database": "ok", "posts": posts})
