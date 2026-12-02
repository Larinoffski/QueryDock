# Local state is used until a remote backend is enabled. To enable the S3 backend:
#   1. Create a private, versioned S3 bucket for state (by hand or in a separate bootstrap config).
#   2. Uncomment the block below and set the bucket, key and region.
#   3. Run `terraform init -migrate-state`.
# `use_lockfile = true` locks the state with a lock object in S3 itself (Terraform >= 1.10), so no DynamoDB table is needed.
#
# terraform {
#   backend "s3" {
#     bucket       = "example-querydock-terraform-state"
#     key          = "querydock/production/terraform.tfstate"
#     region       = "eu-west-1"
#     encrypt      = true
#     use_lockfile = true
#   }
# }
