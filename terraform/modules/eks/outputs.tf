output "cluster_name" {
  value = module.this.cluster_name
}

output "cluster_endpoint" {
  value = module.this.cluster_endpoint
}

output "cluster_security_group_id" {
  value = module.this.cluster_security_group_id
}

output "node_security_group_id" {
  value = module.this.node_security_group_id
}
