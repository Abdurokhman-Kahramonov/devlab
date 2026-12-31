# The same role in the wrong place: on the project, and not on the bucket. Only to see what happens.

resource "google_project_iam_member" "guest" {
  project = local.project
  role    = "roles/storage.objectViewer"
  member  = "serviceAccount:${google_service_account.guest.email}"
}
