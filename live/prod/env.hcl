locals {
  environment = "prod"
  profile     = "production"
  vpc_cidr    = "10.30.0.0/16"

  # Overrides of the profile, see docs/configuration.md
  features = {}
}
