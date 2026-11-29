data "google_project" "this" {
  project_id = var.project_id
}

resource "google_project_service" "apis" {
  for_each = toset([
    "run.googleapis.com",
    "sqladmin.googleapis.com",
    "redis.googleapis.com",
    "secretmanager.googleapis.com",
    "cloudscheduler.googleapis.com",
    "compute.googleapis.com",
    "servicenetworking.googleapis.com",
    "iam.googleapis.com",
  ])
  project            = var.project_id
  service            = each.key
  disable_on_destroy = false
}

resource "random_password" "jwt" {
  length  = 48
  special = false
}

resource "random_password" "postgres" {
  length  = 32
  special = false
}

locals {
  region      = var.region != "" ? var.region : "us-central1"
  production  = var.environment == "production"
  labels      = merge({ app = "cuelearn", environment = var.environment }, var.tags)
  engine_name = "${var.name}-engine"
  render_name = "${var.name}-render"

  # Cloud Run's deterministic service URL: known before the service exists, so the engine can name itself as the scheduler audience.
  engine_url = "https://${local.engine_name}-${data.google_project.this.number}.${local.region}.run.app"

  postgres_host     = var.postgres.create ? google_sql_database_instance.this[0].private_ip_address : var.postgres.host
  postgres_password = var.postgres.create ? random_password.postgres.result : var.postgres.password
  database_url      = "postgres://${var.postgres.username}:${local.postgres_password}@${local.postgres_host}:${var.postgres.port}/${var.postgres.database}?sslmode=require"

  redis_host     = var.redis.create ? google_redis_instance.this[0].host : var.redis.host
  redis_port     = var.redis.create ? google_redis_instance.this[0].port : var.redis.port
  redis_password = var.redis.create ? google_redis_instance.this[0].auth_string : var.redis.password
  redis_tls      = var.redis.create ? true : var.redis.tls
  redis_create   = nonsensitive(var.redis.create)

  bucket = var.storage.create ? google_storage_bucket.uploads[0].name : var.storage.bucket

  engine_env = merge(
    module.contract.engine_env,
    {
      SCHEDULER_AUTH_MODE         = "google"
      SCHEDULER_INVOKER_EMAIL     = google_service_account.scheduler.email
      SCHEDULER_AUDIENCE          = local.engine_url
      EXPORT_RENDER_INVOKER_EMAIL = google_service_account.render.email
      EXPORT_RENDER_JOB           = "projects/${var.project_id}/locations/${local.region}/jobs/${local.render_name}"
      STORAGE_DRIVER              = "gcs"
      STORAGE_BUCKET              = local.bucket
      REDIS_HOST                  = local.redis_host
      REDIS_PORT                  = tostring(local.redis_port)
      REDIS_TLS                   = tostring(local.redis_tls)
    },
    var.extra_env,
  )

  secret_values = merge(
    {
      JWT_SECRET     = random_password.jwt.result
      DATABASE_URL   = local.database_url
      REDIS_PASSWORD = local.redis_password
      LICENSE_KEY    = var.license_key
    },
    local.redis_create ? { REDIS_CA_CERT = join("\n", [for c in google_redis_instance.this[0].server_ca_certs : c.cert]) } : {},
    var.secrets,
  )
  secret_names = concat(
    ["JWT_SECRET", "DATABASE_URL", "REDIS_PASSWORD", "LICENSE_KEY"],
    local.redis_create ? ["REDIS_CA_CERT"] : [],
    nonsensitive(keys(var.secrets)),
  )
}

# ---- identities ----

resource "google_service_account" "engine" {
  project      = var.project_id
  account_id   = "${var.name}-engine"
  display_name = "Cuelearn engine"
}

resource "google_service_account" "render" {
  project      = var.project_id
  account_id   = "${var.name}-render"
  display_name = "Cuelearn render job"
}

resource "google_service_account" "scheduler" {
  project      = var.project_id
  account_id   = "${var.name}-scheduler"
  display_name = "Cuelearn scheduler"
}

# ---- network ----

resource "google_compute_network" "this" {
  project                 = var.project_id
  name                    = "${var.name}-net"
  auto_create_subnetworks = false
  depends_on              = [google_project_service.apis]
}

resource "google_compute_subnetwork" "this" {
  project                  = var.project_id
  name                     = "${var.name}-subnet"
  region                   = local.region
  network                  = google_compute_network.this.id
  ip_cidr_range            = var.network_cidr
  private_ip_google_access = true
}

resource "google_compute_global_address" "private_services" {
  project       = var.project_id
  name          = "${var.name}-private-services"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 20
  network       = google_compute_network.this.id
}

resource "google_service_networking_connection" "this" {
  network                 = google_compute_network.this.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.private_services.name]
}

# Fixed outbound address (static_egress): Cloud NAT on the engine's subnet with one reserved IP.
resource "google_compute_address" "egress" {
  count   = var.static_egress ? 1 : 0
  project = var.project_id
  name    = "${var.name}-egress"
  region  = local.region
}

resource "google_compute_router" "this" {
  count   = var.static_egress ? 1 : 0
  project = var.project_id
  name    = "${var.name}-router"
  region  = local.region
  network = google_compute_network.this.id
}

resource "google_compute_router_nat" "this" {
  count                              = var.static_egress ? 1 : 0
  project                            = var.project_id
  name                               = "${var.name}-nat"
  region                             = local.region
  router                             = google_compute_router.this[0].name
  nat_ip_allocate_option             = "MANUAL_ONLY"
  nat_ips                            = [google_compute_address.egress[0].self_link]
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# ---- data plane ----

resource "google_sql_database_instance" "this" {
  count               = var.postgres.create ? 1 : 0
  project             = var.project_id
  name                = "${var.name}-pg"
  region              = local.region
  database_version    = "POSTGRES_16"
  deletion_protection = local.production
  settings {
    tier              = var.database_tier
    disk_size         = var.postgres.disk_gb
    disk_autoresize   = true
    availability_type = var.postgres.high_availability ? "REGIONAL" : "ZONAL"
    user_labels       = local.labels
    backup_configuration {
      enabled                        = true
      point_in_time_recovery_enabled = true
    }
    ip_configuration {
      ipv4_enabled    = false
      private_network = google_compute_network.this.id
    }
  }
  depends_on = [google_service_networking_connection.this]
}

resource "google_sql_database" "this" {
  count    = var.postgres.create ? 1 : 0
  project  = var.project_id
  name     = var.postgres.database
  instance = google_sql_database_instance.this[0].name
}

resource "google_sql_user" "this" {
  count    = var.postgres.create ? 1 : 0
  project  = var.project_id
  name     = var.postgres.username
  instance = google_sql_database_instance.this[0].name
  password = random_password.postgres.result
}

resource "google_redis_instance" "this" {
  count                   = var.redis.create ? 1 : 0
  project                 = var.project_id
  name                    = "${var.name}-redis"
  region                  = local.region
  tier                    = var.redis.high_availability ? "STANDARD_HA" : "BASIC"
  memory_size_gb          = var.redis.memory_gb
  redis_version           = "REDIS_7_2"
  authorized_network      = google_compute_network.this.id
  auth_enabled            = true
  transit_encryption_mode = "SERVER_AUTHENTICATION"
  labels                  = local.labels
  depends_on              = [google_project_service.apis]
}

resource "google_storage_bucket" "uploads" {
  count                       = var.storage.create ? 1 : 0
  project                     = var.project_id
  name                        = "${var.project_id}-${var.name}-uploads"
  location                    = local.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false
  labels                      = local.labels
  soft_delete_policy {
    retention_duration_seconds = var.storage.soft_delete_days * 86400
  }
}

resource "google_storage_bucket_iam_member" "engine" {
  bucket = local.bucket
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.engine.email}"
}

# The render job only creates objects in the uploads bucket.
resource "google_storage_bucket_iam_member" "render" {
  bucket = local.bucket
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.render.email}"
}

# ---- secrets ----

resource "google_secret_manager_secret" "this" {
  for_each  = toset(local.secret_names)
  project   = var.project_id
  secret_id = "${var.name}-${each.key}"
  labels    = local.labels
  replication {
    auto {}
  }
  depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "this" {
  for_each    = toset(local.secret_names)
  secret      = google_secret_manager_secret.this[each.key].id
  secret_data = local.secret_values[each.key]
}

resource "google_secret_manager_secret_iam_member" "engine" {
  for_each  = toset(local.secret_names)
  project   = var.project_id
  secret_id = google_secret_manager_secret.this[each.key].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.engine.email}"
}

# ---- engine ----

resource "google_cloud_run_v2_service" "engine" {
  project              = var.project_id
  name                 = local.engine_name
  location             = local.region
  ingress              = "INGRESS_TRAFFIC_ALL"
  invoker_iam_disabled = true
  deletion_protection  = local.production
  labels               = local.labels

  template {
    service_account = google_service_account.engine.email
    timeout         = "300s"
    scaling {
      min_instance_count = var.engine_min_instances
      max_instance_count = var.engine_max_instances
    }
    vpc_access {
      egress = var.static_egress ? "ALL_TRAFFIC" : "PRIVATE_RANGES_ONLY"
      network_interfaces {
        network    = google_compute_network.this.id
        subnetwork = google_compute_subnetwork.this.id
      }
    }
    containers {
      image   = module.contract.engine_image
      command = var.datadog_enabled ? null : ["/cuelearn"]
      ports {
        container_port = 8080
      }
      resources {
        limits = {
          cpu    = var.engine_cpu
          memory = var.engine_memory
        }
        cpu_idle          = true
        startup_cpu_boost = true
      }
      dynamic "env" {
        for_each = local.engine_env
        content {
          name  = env.key
          value = env.value
        }
      }
      dynamic "env" {
        for_each = toset(local.secret_names)
        content {
          name = env.key
          value_source {
            secret_key_ref {
              secret  = google_secret_manager_secret.this[env.key].secret_id
              version = "latest"
            }
          }
        }
      }
      startup_probe {
        http_get {
          path = "/health"
        }
        period_seconds    = 10
        failure_threshold = 24
        timeout_seconds   = 5
      }
    }
  }

  depends_on = [
    google_project_service.apis,
    google_secret_manager_secret_version.this,
    google_secret_manager_secret_iam_member.engine,
    google_sql_user.this,
    google_sql_database.this,
  ]
}

# ---- render job: the engine starts it with overrides, once per lesson export ----

resource "google_cloud_run_v2_job" "render" {
  project             = var.project_id
  name                = local.render_name
  location            = local.region
  deletion_protection = local.production
  labels              = local.labels

  template {
    template {
      service_account = google_service_account.render.email
      max_retries     = 0
      timeout         = "3600s"
      containers {
        image = module.contract.render_image
        resources {
          limits = {
            cpu    = var.render_cpu
            memory = var.render_memory
          }
        }
        env {
          name  = "ENGINE_URL"
          value = local.engine_url
        }
        env {
          name  = "SCHEDULER_AUDIENCE"
          value = local.engine_url
        }
        env {
          name  = "RENDER_CONCURRENCY"
          value = "2"
        }
      }
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_cloud_run_v2_job_iam_member" "engine_runs_render" {
  project  = var.project_id
  location = local.region
  name     = google_cloud_run_v2_job.render.name
  role     = "roles/run.jobsExecutorWithOverrides"
  member   = "serviceAccount:${google_service_account.engine.email}"
}

resource "google_service_account_iam_member" "engine_acts_as_render" {
  service_account_id = google_service_account.render.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.engine.email}"
}

# ---- scheduler ----

resource "google_cloud_scheduler_job" "jobs" {
  for_each         = { for j in module.contract.scheduler_jobs : j.name => j }
  project          = var.project_id
  region           = local.region
  name             = "${var.name}-${each.key}"
  schedule         = each.value.schedule
  time_zone        = "Etc/UTC"
  attempt_deadline = "${each.value.attempt_deadline_seconds}s"
  retry_config {
    retry_count = 0
  }
  http_target {
    http_method = "POST"
    uri         = "${local.engine_url}/internal/jobs/${each.key}"
    oidc_token {
      service_account_email = google_service_account.scheduler.email
      audience              = local.engine_url
    }
  }
  depends_on = [google_project_service.apis, google_cloud_run_v2_service.engine]
}

# ---- console ----

resource "google_cloud_run_v2_service" "console" {
  project              = var.project_id
  name                 = "${var.name}-console"
  location             = local.region
  ingress              = "INGRESS_TRAFFIC_ALL"
  invoker_iam_disabled = true
  deletion_protection  = local.production
  labels               = local.labels

  template {
    scaling {
      min_instance_count = 0
      max_instance_count = 5
    }
    containers {
      image = module.contract.client_image
      ports {
        container_port = 8080
      }
      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
        cpu_idle = true
      }
      env {
        name  = "NEXT_PUBLIC_API_URL"
        value = "${module.contract.api_url}/v1"
      }
    }
  }

  depends_on = [google_project_service.apis]
}

# ---- domains ----

resource "google_cloud_run_domain_mapping" "api" {
  count    = var.create_domain_mappings ? 1 : 0
  project  = var.project_id
  location = local.region
  name     = module.contract.api_host
  metadata {
    namespace = var.project_id
  }
  spec {
    route_name = google_cloud_run_v2_service.engine.name
  }
}

resource "google_cloud_run_domain_mapping" "console" {
  count    = var.create_domain_mappings ? 1 : 0
  project  = var.project_id
  location = local.region
  name     = module.contract.client_host
  metadata {
    namespace = var.project_id
  }
  spec {
    route_name = google_cloud_run_v2_service.console.name
  }
}
