locals {
  environment = "sandbox"
  profile     = "sandbox"
  vpc_cidr    = "10.10.0.0/16"

  # Overrides of the profile. See docs/configuration.md for all features, for example:
  # features = { external_secrets = true, monitoring = true, sample_workloads = true }
  features = {}
}
