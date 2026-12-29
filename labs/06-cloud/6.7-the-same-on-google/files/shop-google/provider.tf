# Given by the lab: which cloud, which project, and who you are. You don't have to change anything here.

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "8.12.0"
    }
  }
}

locals {
  project = "acme-000000"
}

provider "google" {
  project     = local.project
  region      = "europe-west1"
  credentials = pathexpand("~/.google/deployer.json") # the key of the service account deployer

  # Where the emulator keeps the rules of the project. Its other addresses are in /etc/environment.
  resource_manager_custom_endpoint = "http://localhost:4588/v1/"
}
