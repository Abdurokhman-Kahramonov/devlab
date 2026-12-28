# The counter of the tea shop: a container that runs on Cloud Run.

resource "google_cloud_run_v2_service" "counter" {
  name                = "tea"
  location            = "europe-west1"
  deletion_protection = false # otherwise neither tofu destroy nor -replace may take it away

  template {
    service_account = google_service_account.guest.email
    containers {
      image = "localhost/devlab/hello:1"
      env {
        name  = "APP_VERSION"
        value = "green-tea"
      }
    }
  }
}

output "url" {
  value = google_cloud_run_v2_service.counter.uri
}
