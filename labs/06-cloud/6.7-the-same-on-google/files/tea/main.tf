# The tea shop's bucket, and the recipe in it.

resource "google_storage_bucket" "recipes" {
  name                        = "${local.project}-tea"
  location                    = "EU"
  uniform_bucket_level_access = true       # only the rules of the bucket count, none on single files
  public_access_prevention    = "enforced" # on the real Google Cloud: a rule for everybody is refused
  force_destroy               = true       # tofu destroy may also delete the files in it
}

resource "google_storage_bucket_object" "recipe" {
  bucket = google_storage_bucket.recipes.name
  name   = "recipe.txt"
  source = "recipe.txt"
}
