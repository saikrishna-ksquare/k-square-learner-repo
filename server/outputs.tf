# What Terraform tells you when it has finished.

output "app_url" {
  description = "Open this in your laptop's browser"
  value       = "http://${aws_instance.claimdesk.public_ip}/docs"
}

output "server_ip" {
  description = "The server's address on the internet"
  value       = aws_instance.claimdesk.public_ip
}

output "server_id" {
  description = "AWS's name for the server"
  value       = aws_instance.claimdesk.id
}

output "door_id" {
  description = "AWS's name for the guard at the door (used in the afternoon)"
  value       = aws_security_group.door.id
}
