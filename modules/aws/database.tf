resource "aws_db_subnet_group" "main" {
  count      = local.pg_create ? 1 : 0
  name       = var.name
  subnet_ids = local.private_subnets
  tags       = local.tags
}

resource "aws_db_instance" "main" {
  count                      = local.pg_create ? 1 : 0
  identifier                 = var.name
  engine                     = "postgres"
  engine_version             = "16"
  instance_class             = var.db_instance_class
  allocated_storage          = local.pg_disk_gb
  storage_type               = "gp3"
  storage_encrypted          = true
  db_name                    = local.pg_database
  username                   = local.pg_username
  password                   = random_password.db[0].result
  port                       = local.pg_port
  multi_az                   = local.pg_ha
  db_subnet_group_name       = aws_db_subnet_group.main[0].name
  vpc_security_group_ids     = [aws_security_group.db[0].id]
  publicly_accessible        = false
  backup_retention_period    = 7
  auto_minor_version_upgrade = true
  deletion_protection        = var.environment == "production"
  skip_final_snapshot        = false
  final_snapshot_identifier  = "${var.name}-final"
  tags                       = local.tags
}
