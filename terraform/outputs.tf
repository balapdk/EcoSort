output "resource_group_name" {
  value = data.azurerm_resource_group.ecosort.name
}

output "vm_name" {
  value = azurerm_linux_virtual_machine.ecosort_vm.name
}

output "vm_id" {
  value = azurerm_linux_virtual_machine.ecosort_vm.id
}

output "public_ip" {
  value = azurerm_public_ip.ecosort_ip.ip_address
}

output "ssh_command" {
  value = "ssh -i /root/.ssh/ecosort_key ${var.admin_username}@${azurerm_public_ip.ecosort_ip.ip_address}"
}