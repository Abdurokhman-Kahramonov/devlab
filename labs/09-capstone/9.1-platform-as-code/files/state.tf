# The value comes from TF_VAR_state_passphrase.
variable "state_passphrase" {
  type      = string
  sensitive = true
}

terraform {
  # Where the state is.
  backend "http" {
    address        = "http://ci:3000/api/packages/learner/terraform/state/tearoom"
    lock_address   = "http://ci:3000/api/packages/learner/terraform/state/tearoom/lock"
    unlock_address = "http://ci:3000/api/packages/learner/terraform/state/tearoom/lock"
    lock_method    = "POST"
    unlock_method  = "DELETE"
  }

  # How it is closed before it goes there.
  encryption {
    key_provider "pbkdf2" "tearoom" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "tearoom" {
      keys = key_provider.pbkdf2.tearoom
    }
    state {
      method   = method.aes_gcm.tearoom
      enforced = true
    }
  }
}
