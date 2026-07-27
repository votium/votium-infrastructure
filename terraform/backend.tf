terraform {
  backend "s3" {
    bucket         = "votium-terraform-state-dev"
    key            = "terraform.tfstate"
    region         = "us-east-2"
    encrypt        = true
    dynamodb_table = "votium-terraform-locks-dev"
  }
}
