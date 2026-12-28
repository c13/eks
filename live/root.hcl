# Shared by every unit: provider, remote state and naming. Personal and account-specific values
# come from environment variables (see .env.example), because this repository is public.
locals {
  env         = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  project     = get_env("PROJECT", "eks-lab")
  region      = get_env("AWS_REGION")
  account_id  = get_env("AWS_ACCOUNT_ID")
  name        = "${local.project}-${local.env.environment}"
  state_scope = "${local.project}-tfstate-${local.env.environment}"
}

remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = {
    # One bucket per environment, so access to sandbox state never implies access to prod state.
    bucket       = "${local.state_scope}-${local.account_id}"
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = local.region
    encrypt      = true
    use_lockfile = true
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region = "${local.region}"

      # Stops a run with credentials of another account.
      allowed_account_ids = ["${local.account_id}"]

      default_tags {
        tags = {
          Project     = "${local.project}"
          Environment = "${local.env.environment}"
          ManagedBy   = "terraform"
        }
      }

      # Written by scripts/ttl.sh, not by Terraform.
      ignore_tags {
        keys = ["ExpiresAt"]
      }
    }
  EOF
}

terraform {
  # modules/*/.terraform.lock.hcl is the only source of provider versions.
  copy_terraform_lock_file = false

  extra_arguments "lock_timeout" {
    commands  = ["apply", "destroy", "refresh", "import"]
    arguments = ["-lock-timeout=5m"]
  }
}
