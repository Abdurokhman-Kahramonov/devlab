from django.contrib import admin
from django.urls import include, path

from blog import views

urlpatterns = [
    path("admin/", admin.site.urls),
    path("health", views.health, name="health"),
    path("", include("blog.urls")),
]
