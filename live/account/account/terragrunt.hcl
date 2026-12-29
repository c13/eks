include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}//modules/account"
}

inputs = {
  project           = get_env("PROJECT", "eks-lab")
  github_repository = get_env("GITHUB_REPOSITORY_NAME", "")
  ci_environments   = compact(split(",", get_env("CI_ENVIRONMENTS", "")))
  budget_email      = get_env("BUDGET_EMAIL", "")
}
