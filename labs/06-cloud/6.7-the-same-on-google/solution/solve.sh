#!/usr/bin/env bash
# Lab 6.7: solves the lab as `learner` would, without questions. Safe to run more than once. After a hard kill (kill -9) during an apply
# run setup.sh first: then something can be in the cloud that isn't in the state, and the next apply says "already exists".
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export GOOGLE_STORAGE_CUSTOM_ENDPOINT=http://localhost:4588/storage/v1/ GOOGLE_IAM_BETA_CUSTOM_ENDPOINT=http://localhost:4588/v1/
export GOOGLE_COMPUTE_CUSTOM_ENDPOINT=http://localhost:4588/compute/v1/ GOOGLE_CLOUD_RUN_V2_CUSTOM_ENDPOINT=http://localhost:4588/v2/
export TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/shop-google
cat >main.tf <<'CODE'
resource "google_storage_bucket" "prices" {
  name                        = "${local.project}-prices"
  location                    = "EU"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = true
}

resource "google_storage_bucket_object" "prices" {
  bucket = google_storage_bucket.prices.name
  name   = "prices.csv"
  source = "prices.csv"
}

resource "google_service_account" "reader" {
  account_id   = "price-reader"
  display_name = "Reads the price list"
}

resource "google_storage_bucket_iam_member" "reader" {
  bucket = google_storage_bucket.prices.name
  role   = "roles/storage.objectViewer"
  member = "serviceAccount:${google_service_account.reader.email}"
}

resource "google_cloud_run_v2_service" "shop" {
  name                = "shop"
  location            = "europe-west1"
  deletion_protection = false
  template {
    service_account = google_service_account.reader.email
    containers {
      image = "localhost/devlab/hello:1"
      env {
        name  = "APP_VERSION"
        value = trimspace(file("VERSION"))
      }
    }
  }
}

output "url" {
  value = google_cloud_run_v2_service.shop.uri
}
CODE
tofu init -no-color -input=false </dev/null >/dev/null
tofu apply -no-color -input=false -auto-approve </dev/null
url=$(tofu output -raw url)
word=$(cat VERSION)
for _ in $(seq 30); do
  if [[ "$(curl -s -m 2 "$url" || true)" == "Hello from go-hello $word on "* ]]; then exit 0; fi
  sleep 1
done
echo "The service shop doesn't answer with $word." >&2
exit 1
LEARNER
