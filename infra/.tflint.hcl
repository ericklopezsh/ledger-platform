# tflint --init downloads the plugin (CI passes GITHUB_TOKEN to avoid rate limits).
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

# The vault is protected by purge protection + soft delete. prevent_destroy would also
# block the planned teardown of the shared layer at the end of the project.
rule "azurerm_resources_missing_prevent_destroy" {
  enabled = false
}
