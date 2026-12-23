variable "datacenter" { type = string }
variable "cluster" { type = string }
variable "datastore" { type = string }
variable "network" { type = string }
variable "template" { type = string }
variable "name" { type = string }
variable "cpus" {
  type    = number
  default = 2
}
variable "memory_mb" {
  type    = number
  default = 4096
}
