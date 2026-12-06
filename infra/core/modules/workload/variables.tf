variable "namespace" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "asg_vpc_zone_identifier" {
  type = list(string)
}

variable "asg_target_group_arns" {
  type = list(string)
}

variable "asg_deploy_version" {
  type = string
}

variable "asg_max_size" {
  type = number
}

variable "asg_min_size" {
  type = number
}

variable "asg_desired_capacity" {
  type = number
}

variable "lt_allow_access_security_group_ids" {
  type = list(string)
}

variable "lt_service_port" {
  type = number
}

variable "lt_instance_type" {
  type = string
}

variable "lt_user_data_db_host" {
  type = string
}

variable "lt_user_data_db_port" {
  type = string
}

variable "lt_user_data_db_name" {
  type = string
}

variable "lt_user_data_db_username" {
  type = string
}

variable "lt_user_data_db_password" {
  type = string
}

variable "lt_user_data_s3_bucket" {
  type = string
}

variable "iamrole_policy_arns" {
  type = list(string)
}