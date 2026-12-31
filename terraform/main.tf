data "azurerm_resource_group" "ecosort" {
  name = var.resource_group_name
}

resource "azurerm_virtual_network" "ecosort_vnet" {
  name                = "vnet-ecosort-05"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.ecosort.name
  address_space       = ["10.20.0.0/16"]

  tags = {
    project = "EcoSort"
  }
}

resource "azurerm_subnet" "ecosort_subnet" {
  name                 = "subnet-ecosort-05"
  resource_group_name  = data.azurerm_resource_group.ecosort.name
  virtual_network_name = azurerm_virtual_network.ecosort_vnet.name
  address_prefixes     = ["10.20.1.0/24"]
}

resource "azurerm_network_security_group" "ecosort_nsg" {
  name                = "nsg-ecosort-05"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.ecosort.name

  security_rule {
    name                       = "AllowSSH"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.allowed_ssh_cidr
    destination_address_prefix = "*"
  }

  tags = {
    project = "EcoSort"
  }
}

resource "azurerm_public_ip" "ecosort_ip" {
  name                = "pip-ecosort-05"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.ecosort.name
  allocation_method   = "Static"
  sku                 = "Standard"

  tags = {
    project = "EcoSort"
  }
}

resource "azurerm_network_interface" "ecosort_nic" {
  name                = "nic-ecosort-05"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.ecosort.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.ecosort_subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.ecosort_ip.id
  }

  tags = {
    project = "EcoSort"
  }
}

resource "azurerm_network_interface_security_group_association" "ecosort_assoc" {
  network_interface_id      = azurerm_network_interface.ecosort_nic.id
  network_security_group_id = azurerm_network_security_group.ecosort_nsg.id
}

resource "azurerm_linux_virtual_machine" "ecosort_vm" {
  name                = "vm-ecosort-05"
  resource_group_name = data.azurerm_resource_group.ecosort.name
  location            = var.location
  size                = var.vm_size

  admin_username                  = var.admin_username
  disable_password_authentication = true

  network_interface_ids = [
    azurerm_network_interface.ecosort_nic.id
  ]

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  tags = {
    project = "EcoSort"
  }

  depends_on = [
    azurerm_network_interface_security_group_association.ecosort_assoc
  ]
}