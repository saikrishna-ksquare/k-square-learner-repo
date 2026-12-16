# The inputs: everything that changes from person to person or client to client.
# The values go in terraform.tfvars, never in main.tf.

variable "my_ip" {
  description = "Your laptop's internet address, from https://checkip.amazonaws.com"
  type        = string

  validation {
    condition     = can(cidrhost("${var.my_ip}/32", 0))
    error_message = "my_ip must be 4 numbers with dots, for example 203.0.113.25. Open https://checkip.amazonaws.com on your laptop and copy what it shows."
  }
}

variable "app_version" {
  description = "Which version (Git tag) of ClaimDesk the server installs"
  type        = string
  default     = "day-03-start"
}

variable "app_env" {
  description = "The name ClaimDesk shows for this setup, for example dev or demo"
  type        = string
  default     = "dev"
}
