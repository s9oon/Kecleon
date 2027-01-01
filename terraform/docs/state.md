# Terraform state

Both roots currently use local state. Before this manages a real cluster, move
state to S3: create a bucket (for example `kecleon-terraform-state`) and enable
the commented `backend "s3"` block in both roots, using a different `key` per
root. Then run `terraform init -migrate-state` in each directory and update the
`terraform_remote_state` backend in `platform/main.tf` to match.

State files are ignored by git. Never commit them.
