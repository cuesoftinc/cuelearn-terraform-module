resource "random_password" "jwt" {
  length  = 48
  special = false
}

resource "random_password" "scheduler" {
  length  = 48
  special = false
}

resource "random_password" "postgres" {
  length  = 32
  special = false
}

resource "random_password" "redis" {
  length  = 32
  special = false
}

resource "random_password" "minio" {
  length  = 32
  special = false
}

locals {
  prefix = var.name

  postgres_host     = var.postgres.create ? "${local.prefix}-postgres" : var.postgres.host
  postgres_password = var.postgres.create ? random_password.postgres.result : var.postgres.password
  postgres_ssl      = var.postgres.create ? "disable" : "require"
  database_url      = "postgres://${var.postgres.username}:${local.postgres_password}@${local.postgres_host}:${var.postgres.port}/${var.postgres.database}?sslmode=${local.postgres_ssl}"

  redis_host     = var.redis.create ? "${local.prefix}-redis" : var.redis.host
  redis_password = var.redis.create ? random_password.redis.result : var.redis.password
  redis_tls      = var.redis.create ? false : var.redis.tls

  bucket           = var.storage.bucket != "" ? var.storage.bucket : "${local.prefix}-uploads"
  storage_endpoint = var.storage.create ? "http://${local.prefix}-minio:9000" : var.storage.endpoint
  storage_region   = var.storage.region != "" ? var.storage.region : "us-east-1"
  storage_key      = var.storage.create ? "${local.prefix}-minio" : var.storage.access_key
  storage_secret   = var.storage.create ? random_password.minio.result : var.storage.secret_key

  engine_host = "${local.prefix}-engine"
  engine_url  = "http://${local.engine_host}:8080"

  engine_env = merge(
    module.contract.engine_env,
    {
      SCHEDULER_AUTH_MODE     = "shared-secret"
      SCHEDULER_SHARED_SECRET = random_password.scheduler.result
      RENDER_DISPATCH         = "pull"
      RUN_MIGRATIONS_ON_BOOT  = "true"
      DATABASE_URL            = local.database_url
      REDIS_HOST              = local.redis_host
      REDIS_PORT              = tostring(var.redis.port)
      REDIS_PASSWORD          = local.redis_password
      REDIS_TLS               = tostring(local.redis_tls)
      JWT_SECRET              = random_password.jwt.result
      LICENSE_KEY             = var.license_key
      STORAGE_DRIVER          = "s3"
      STORAGE_BUCKET          = local.bucket
      STORAGE_S3_REGION       = local.storage_region
      STORAGE_S3_ENDPOINT     = local.storage_endpoint
      AWS_ACCESS_KEY_ID       = local.storage_key
      AWS_SECRET_ACCESS_KEY   = local.storage_secret
      SESSION_COOKIE_SECURE   = "true"
    },
    var.redis.ca_cert == "" ? {} : { REDIS_CA_CERT = var.redis.ca_cert },
    var.secrets,
  )

  cron_lines = [for j in module.contract.scheduler_jobs :
    "${j.schedule} wget -q -O /dev/null -T ${j.attempt_deadline_seconds} --header \"Authorization: Bearer ${random_password.scheduler.result}\" --post-data \"\" ${local.engine_url}/internal/jobs/${j.name}"
  ]

  caddy_tls = var.tls_internal ? "  tls internal\n" : ""
  caddyfile = <<-EOT
    {
    %{if var.acme_email != ""~}
      email ${var.acme_email}
    %{endif~}
    }

    ${module.contract.api_host} {
    ${local.caddy_tls}  encode zstd gzip
      # The cron and render containers reach the engine on the private network; the public host never serves these routes.
      @internal path /internal/* /v1/internal/*
      respond @internal 404
      reverse_proxy ${local.engine_host}:8080
    }

    ${module.contract.client_host} {
    ${local.caddy_tls}  encode zstd gzip
      reverse_proxy ${local.prefix}-console:8080
    }
  EOT

  dns_target = var.public_ip != "" ? var.public_ip : "<public IP of this host>"
}

resource "docker_network" "this" {
  name = "${local.prefix}-net"
}

resource "docker_image" "engine" {
  name         = module.contract.engine_image
  keep_locally = true
}

resource "docker_image" "console" {
  name         = module.contract.client_image
  keep_locally = true
}

resource "docker_image" "render" {
  name         = module.contract.render_image
  keep_locally = true
}

resource "docker_image" "postgres" {
  count        = var.postgres.create ? 1 : 0
  name         = var.postgres_image
  keep_locally = true
}

resource "docker_image" "redis" {
  count        = var.redis.create ? 1 : 0
  name         = var.redis_image
  keep_locally = true
}

resource "docker_image" "minio" {
  count        = var.storage.create ? 1 : 0
  name         = var.minio_image
  keep_locally = true
}

resource "docker_image" "mc" {
  count        = var.storage.create ? 1 : 0
  name         = var.mc_image
  keep_locally = true
}

resource "docker_image" "caddy" {
  name         = var.caddy_image
  keep_locally = true
}

resource "docker_image" "cron" {
  name         = var.cron_image
  keep_locally = true
}

resource "docker_volume" "postgres" {
  count = var.postgres.create ? 1 : 0
  name  = "${local.prefix}-pgdata"
}

resource "docker_volume" "redis" {
  count = var.redis.create ? 1 : 0
  name  = "${local.prefix}-redisdata"
}

resource "docker_volume" "minio" {
  count = var.storage.create ? 1 : 0
  name  = "${local.prefix}-miniodata"
}

resource "docker_volume" "caddy_data" {
  name = "${local.prefix}-caddy-data"
}

resource "docker_volume" "caddy_config" {
  name = "${local.prefix}-caddy-config"
}

resource "docker_container" "postgres" {
  count   = var.postgres.create ? 1 : 0
  name    = local.postgres_host
  image   = docker_image.postgres[0].image_id
  restart = "unless-stopped"
  env = [
    "POSTGRES_USER=${var.postgres.username}",
    "POSTGRES_PASSWORD=${random_password.postgres.result}",
    "POSTGRES_DB=${var.postgres.database}",
  ]
  volumes {
    volume_name    = docker_volume.postgres[0].name
    container_path = "/var/lib/postgresql/data"
  }
  networks_advanced {
    name = docker_network.this.name
  }
  healthcheck {
    test     = ["CMD-SHELL", "pg_isready -U ${var.postgres.username}"]
    interval = "5s"
    timeout  = "3s"
    retries  = 10
  }
}

resource "docker_container" "redis" {
  count   = var.redis.create ? 1 : 0
  name    = local.redis_host
  image   = docker_image.redis[0].image_id
  restart = "unless-stopped"
  command = ["valkey-server", "--requirepass", random_password.redis.result, "--appendonly", "yes"]
  volumes {
    volume_name    = docker_volume.redis[0].name
    container_path = "/data"
  }
  networks_advanced {
    name = docker_network.this.name
  }
}

resource "docker_container" "minio" {
  count   = var.storage.create ? 1 : 0
  name    = "${local.prefix}-minio"
  image   = docker_image.minio[0].image_id
  restart = "unless-stopped"
  command = ["server", "/data"]
  env = [
    "MINIO_ROOT_USER=${local.storage_key}",
    "MINIO_ROOT_PASSWORD=${random_password.minio.result}",
  ]
  volumes {
    volume_name    = docker_volume.minio[0].name
    container_path = "/data"
  }
  networks_advanced {
    name = docker_network.this.name
  }
}

# Creates the uploads bucket once, keeps old object versions for storage.soft_delete_days, then exits.
resource "docker_container" "bucket" {
  count      = var.storage.create ? 1 : 0
  name       = "${local.prefix}-bucket-init"
  image      = docker_image.mc[0].image_id
  restart    = "no"
  must_run   = false
  entrypoint = ["/bin/sh", "-c"]
  command = [join(" ", [
    "until mc alias set local ${local.storage_endpoint} ${local.storage_key} ${random_password.minio.result}; do sleep 2; done;",
    "mc mb --ignore-existing local/${local.bucket};",
    "mc version enable local/${local.bucket};",
    "mc ilm rule add --noncurrent-expire-days ${var.storage.soft_delete_days} local/${local.bucket} || true",
  ])]
  networks_advanced {
    name = docker_network.this.name
  }
  depends_on = [docker_container.minio]
}

resource "docker_container" "engine" {
  name       = local.engine_host
  image      = docker_image.engine.image_id
  restart    = "unless-stopped"
  entrypoint = var.datadog_enabled ? null : ["/cuelearn"]
  env        = [for k, v in local.engine_env : "${k}=${v}"]
  networks_advanced {
    name = docker_network.this.name
  }
  healthcheck {
    test         = ["CMD", "/cuelearn", "healthcheck"]
    interval     = "10s"
    timeout      = "6s"
    retries      = 6
    start_period = "60s"
  }
  depends_on = [docker_container.postgres, docker_container.redis, docker_container.bucket]
}

resource "docker_container" "console" {
  name    = "${local.prefix}-console"
  image   = docker_image.console.image_id
  restart = "unless-stopped"
  env = [
    "NEXT_PUBLIC_API_URL=${module.contract.api_url}/v1",
  ]
  networks_advanced {
    name = docker_network.this.name
  }
}

resource "docker_container" "render" {
  count    = var.render_workers
  name     = "${local.prefix}-render-${count.index + 1}"
  image    = docker_image.render.image_id
  restart  = "unless-stopped"
  memory   = 8192
  shm_size = 1024
  env = [
    "RENDER_MODE=worker",
    "ENGINE_URL=${local.engine_url}",
    "SCHEDULER_SHARED_SECRET=${random_password.scheduler.result}",
    "RENDER_CONCURRENCY=2",
  ]
  networks_advanced {
    name = docker_network.this.name
  }
  depends_on = [docker_container.engine]
}

resource "docker_container" "cron" {
  name       = "${local.prefix}-cron"
  image      = docker_image.cron.image_id
  restart    = "unless-stopped"
  entrypoint = ["crond"]
  command    = ["-f", "-l", "8", "-c", "/etc/crontabs", "-L", "/dev/stdout"]
  upload {
    file        = "/etc/crontabs/root"
    permissions = "0600"
    content     = "${join("\n", local.cron_lines)}\n"
  }
  networks_advanced {
    name = docker_network.this.name
  }
  depends_on = [docker_container.engine]
}

resource "docker_container" "caddy" {
  name    = "${local.prefix}-caddy"
  image   = docker_image.caddy.image_id
  restart = "unless-stopped"
  ports {
    internal = 80
    external = var.http_port
  }
  ports {
    internal = 443
    external = var.https_port
  }
  upload {
    file    = "/etc/caddy/Caddyfile"
    content = local.caddyfile
  }
  volumes {
    volume_name    = docker_volume.caddy_data.name
    container_path = "/data"
  }
  volumes {
    volume_name    = docker_volume.caddy_config.name
    container_path = "/config"
  }
  networks_advanced {
    name = docker_network.this.name
  }
  depends_on = [docker_container.engine, docker_container.console]
}
