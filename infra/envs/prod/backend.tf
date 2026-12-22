# Estado remoto en S3 con bloqueo nativo (use_lockfile, sin DynamoDB).
# bucket y region se pasan con: terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    key          = "parking/prod/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
