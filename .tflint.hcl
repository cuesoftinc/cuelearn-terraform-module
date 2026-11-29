plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# The shared contract variables are copied into every target; a target may not use all of them.
rule "terraform_unused_declarations" {
  enabled = false
}

plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

plugin "google" {
  enabled = true
  version = "0.41.0"
  source  = "github.com/terraform-linters/tflint-ruleset-google"
}

# The cache runs on the engine's default parameter group and sets no parameters of its own.
rule "aws_elasticache_replication_group_default_parameter_group" {
  enabled = false
}

# prevent_destroy would block make destroy, which the module supports.
rule "azurerm_resources_missing_prevent_destroy" {
  enabled = false
}
