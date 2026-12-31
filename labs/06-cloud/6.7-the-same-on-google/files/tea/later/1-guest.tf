# An account for a program, and what it may do: read in this one bucket.

resource "google_service_account" "guest" {
  account_id   = "tea-guest"
  display_name = "Reads the recipe"
}

resource "google_storage_bucket_iam_member" "guest" {
  bucket = google_storage_bucket.recipes.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.guest.email}"
}
