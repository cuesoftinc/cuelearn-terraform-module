plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# The shared contract variables are copied into every target; a target may not use all of them.
rule "terraform_unused_declarations" {
  enabled = false
}
