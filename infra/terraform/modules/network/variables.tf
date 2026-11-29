variable "name" {
  description = "Name prefix for the resources."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC; split into /20 subnets (two public, two private)."
  type        = string
}
