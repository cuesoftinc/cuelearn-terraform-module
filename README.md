# Cuelearn Terraform module

One command deploys [Cuelearn](https://cuelearn.cuesoft.io) into your own cloud: the engine API, the console, a database, a cache, file storage, the scheduled jobs and the lesson video renderer. It runs from public Docker Hub images (`docker.io/cuesoft/cuelearn`, `cuelearn-client`, `cuelearn-render`), so no source code or registry login is needed.

| Target | What it creates |
| --- | --- |
| `docker` | One host: engine, console, Postgres 16, Valkey (Redis), MinIO storage, a cron container for the scheduled jobs, render workers and Caddy with automatic HTTPS |
| `gcp` | Cloud Run engine and console, a Cloud Run render job, Cloud Scheduler jobs, Cloud SQL Postgres 16, Memorystore Redis, a Cloud Storage uploads bucket (7 day soft delete), Secret Manager, domain mappings, a private network |
| `aws` | ECS Fargate engine, console and render workers, RDS Postgres 16, ElastiCache, an S3 uploads bucket, an Application Load Balancer with an ACM certificate, EventBridge schedules, Secrets Manager |
| `azure` | Container Apps engine, console and render worker, PostgreSQL Flexible Server 16, Azure Managed Redis, Blob storage, scheduled Container Apps jobs, Key Vault |

Every target takes the same inputs and gives the same outputs (the contract in [`modules/contract`](modules/contract)), so moving between clouds changes only the target-specific settings.

## Before you start

1. A licence key for your deployment, issued by Cuesoft. The engine checks it with the licence authority (`licensing_api_url`, default `https://api.cuesoft.io`) and keeps serving the last good answer for 7 days if the authority cannot be reached.
2. A domain you control. The module uses `api.<domain>` for the API and `app.<domain>` for the console (change them with `api_subdomain` and `client_subdomain`).
3. Credentials for your cloud and its CLI (`gcloud`, `aws`, `az`), or Docker on the host for the `docker` target.
4. OpenTofu 1.6 or later (recommended) or Terraform 1.6 or later. AWS state locking uses `use_lockfile`, which needs OpenTofu 1.10 or Terraform 1.10.

## Quick start

```bash
git clone https://github.com/cuesoftinc/cuelearn-terraform-module.git
cd cuelearn-terraform-module
make tfvars CLOUD=gcp   # or docker, aws, azure
$EDITOR partner.tfvars
make plan CLOUD=gcp
make deploy CLOUD=gcp   # apply
```

`make deploy` runs `deploy.sh`, which reads `partner.tfvars`, creates the remote state bucket for `gcp`, `aws` and `azure` (versioned, encrypted, private, owned by you), runs `init` and the action, and prints the DNS records to create. `partner.tfvars` holds secrets: it is git-ignored, keep it out of version control. State holds secrets too, so keep the state bucket private.

Run it from the cloud's own shell (Google Cloud Shell, AWS CloudShell, Azure Cloud Shell) and the CLI is already signed in.

## After the first apply

1. Create the DNS records the script prints (the `dns_records` output). On AWS this includes the certificate validation records: once they resolve, set `certificate_validated = true` in `partner.tfvars` and apply again. On Azure, after the records resolve, set `custom_domains_bound = true` and apply again. On Google Cloud the domain must be verified in Search Console before the mappings are created.
2. Open `https://api.<domain>/ready`. It answers 200 when the database and cache are healthy.
3. Open `https://app.<domain>` and sign in as `super_admin_email` (see Signing in).

## Settings

| Setting | Purpose |
| --- | --- |
| `domain` | Your base domain |
| `license_key` | The licence key Cuesoft issued |
| `licensing_api_url` | Licence authority origin, default `https://api.cuesoft.io` |
| `environment` | `production` (default) or `staging` |
| `image_tag`, `client_image_tag`, `render_image_tag` | Pinned releases, never `latest`. Upgrade by changing the tag and applying |
| `super_admin_email`, `institution_name` | The first Owner and the institution created at boot |
| `secrets` | Your own keys, stored in the cloud's secret store (see below) |
| `extra_env` | Extra non-secret engine settings |
| `postgres`, `redis`, `storage` | `create = true` (default) builds one; `create = false` uses yours (`host`, `password`, `bucket`). `redis.ca_cert` is the PEM of a private CA that signed your Redis (`docker` target; elsewhere put it in `secrets` as `REDIS_CA_CERT`) |
| `static_egress` | Fixed outbound IP, for payment or bank APIs that allowlist an address |
| `datadog_enabled`, `datadog_site` | `false` (default): the engine starts directly with tracing disabled (`DD_TRACE_ENABLED=false`). `true`: the engine starts through Datadog's wrapper; put `DD_API_KEY` in `secrets` |

Each example folder has the target-specific settings (project, region, instance sizes) in its `variables.tf`.

## Secrets

The module generates the secrets it owns (`JWT_SECRET`, the database and cache passwords, the scheduler secret) and puts them in the cloud's secret store: Secret Manager, Secrets Manager or Key Vault (the `docker` target has no store: they are container environment variables). Keys you hold go in `secrets`, upper-case setting name to value:

```hcl
secrets = {
  GOOGLE_CLIENT_ID     = "..."
  GOOGLE_CLIENT_SECRET = "..."
  GOOGLE_REDIRECT_URI  = "https://api.learn.example.com/v1/auth/sso/google/callback"
  BREVO_API_KEY        = "..."
  BREVO_FROM_EMAIL     = "learn@example.com"
}
```

The `secret_refs` output lists where each one lives, never the values.

## Signing in

A deployed engine signs people in with Google (the three `GOOGLE_` settings above, an OAuth client whose authorised redirect URI is `https://api.<domain>/v1/auth/sso/google/callback`) or with an OpenID Connect provider (`OIDC_ISSUER_URL`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`, `OIDC_REDIRECT_URL`, set together). Google sign-in admits existing users only, so `super_admin_email` must be the Google account of your first Owner.

## Optional features

| Feature | Settings |
| --- | --- |
| Email (invitations, weekly parent report) | `BREVO_API_KEY`, `BREVO_FROM_EMAIL` in `secrets` |
| WhatsApp reports | `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID` in `secrets` |
| AI outlines, assistant and voice | A Gemini-compatible gateway: `GEMINI_PROXY_URL` in `extra_env` and `GEMINI_PROXY_KEY` in `secrets` |
| Catalogue and certificates | `SERVICE_KEY` in `secrets`. It must equal the `SERVICE_KEY` of the Cueprise deployment the engine talks to (`licensing_api_url`), or every call between the two fails |

Google Meet links, YouTube publishing and Places lookup need Google Workspace or Google API credentials and answer 503 until configured.

## How the pieces work

- **Scheduled jobs.** Five jobs (`completion-sweep`, `revoice`, `lesson-drafts` every minute, `lesson-opens` daily, `parent-weekly-report` weekly) are `POST /internal/jobs/<name>` calls. On Google Cloud, Cloud Scheduler signs them; elsewhere a cron container, EventBridge or a Container Apps job sends the generated shared secret as a bearer token (`SCHEDULER_AUTH_MODE=shared-secret`).
- **AWS schedules** use EventBridge API destinations, which give up waiting after 5 seconds: a job that takes longer shows as failed in EventBridge while the engine keeps working, and the next tick is the retry.
- **Lesson video renders.** On Google Cloud the engine starts a Cloud Run job per export. Elsewhere render workers ask the engine for work (`RENDER_DISPATCH=pull`), so add workers for more parallel renders. Each worker needs 4 vCPU and 8 GiB.
- **Memorystore CA (Google Cloud).** The created Redis serves TLS with its own per-instance CA on port 6378. The module stores that CA in Secret Manager as `REDIS_CA_CERT` and the engine adds it to its trusted roots.
- **Database startup retry.** At boot the engine retries the first database connection and the migrations for `DATABASE_STARTUP_RETRY_SECONDS` (engine default 180). On Azure the module sets 60.
- **Container health.** The `docker` and `aws` engine containers run `/cuelearn healthcheck`, which asks the engine's own `/ready`. It needs an engine image that has the subcommand (the default `image_tag`); an older pinned `image_tag` fails the check.
- **Migrations** run when the engine boots. The first deploy runs one engine instance so one boot migrates.
- **Images are amd64 only.**

## Remove everything

```bash
make destroy CLOUD=gcp
```

Production databases are deletion protected: turn protection off in your cloud first. The state bucket created by `deploy.sh` is kept; delete it yourself when done.

## Checks

`make check` runs every check (`make help` lists the rest); the `check` workflow runs the same targets on every pull request and push to main:

```bash
make fmt-check        # fails if a Terraform file is not formatted (make fmt formats them)
make contract-check   # fails if a target drifts from the shared contract
make leak-check       # fails on an internal path, tool name, real email, project id or credential
make validate         # terraform validate on each module and example
make lint             # tflint (terraform, aws, azurerm and google rulesets) on each module and example
```

## Releases

`make release` tags main and creates the GitHub release from main, and no workflow runs on it:

```bash
make release VERSION=vX.Y.Z NOTES="What changed."
```

## Licence

MIT, see [LICENSE](LICENSE).
