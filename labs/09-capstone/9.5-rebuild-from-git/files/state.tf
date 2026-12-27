# As in lab 9.1: the state is in Gitea, with a lock, and encrypted before it goes there.
variable "state_passphrase" {
  type      = string
  sensitive = true
}

terraform {
  backend "http" {
    address        = "http://ci:3000/api/packages/learner/terraform/state/bakery"
    lock_address   = "http://ci:3000/api/packages/learner/terraform/state/bakery/lock"
    unlock_address = "http://ci:3000/api/packages/learner/terraform/state/bakery/lock"
    lock_method    = "POST"
    unlock_method  = "DELETE"
  }

  encryption {
    key_provider "pbkdf2" "bakery" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "bakery" {
      keys = key_provider.pbkdf2.bakery
    }
    state {
      method   = method.aes_gcm.bakery
      enforced = true
    }
  }
}
