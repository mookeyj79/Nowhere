# OpenTofu only

Terraform was installed beside OpenTofu, with a parallel set of `tf*` aliases. Only OpenTofu is in use. Terraform is gone from `shared/tools.json` (winget and the Linux release pin), and so are its aliases (`tf`, `tfi`, `tfp`, `tfa`, `tfd`, `tff`) and their parity rows. The `to*` aliases (`to`, `toi`, `topl`, `toa`) stay. Starship's `terraform` module stays too: OpenTofu keeps the same `.terraform` directory, so the module still shows the workspace.

Bootstrap does not uninstall a terraform that an earlier bootstrap put in place. Remove it by hand (`rm ~/.local/bin/terraform`, or `winget uninstall Hashicorp.Terraform`).
