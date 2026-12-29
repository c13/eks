locals {
  environment = "staging"
  profile     = "production"
  vpc_cidr    = "10.20.0.0/16"

  # Overrides of the profile, see docs/configuration.md
  features = {}
}
