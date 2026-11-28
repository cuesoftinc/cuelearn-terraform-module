#!/usr/bin/env bash
# One command setup: CLOUD=docker|gcp|aws|azure ./deploy.sh [plan|apply|destroy]
# Reads partner.tfvars, creates the remote state bucket for gcp, aws and azure, then runs OpenTofu (or Terraform).
set -euo pipefail

cd "$(dirname "$0")"
CLOUD="${CLOUD:-}"
ACTION="${1:-apply}"
TFVARS="${TFVARS:-$PWD/partner.tfvars}"
NAME="${NAME:-cuelearn}"

case "$CLOUD" in docker | gcp | aws | azure) ;; *)
  echo "Set CLOUD to docker, gcp, aws or azure, for example: CLOUD=gcp ./deploy.sh" >&2
  exit 2
  ;;
esac
case "$ACTION" in plan | apply | destroy) ;; *)
  echo "Usage: CLOUD=<cloud> ./deploy.sh [plan|apply|destroy]" >&2
  exit 2
  ;;
esac
[ -f "$TFVARS" ] || { echo "Missing $TFVARS: copy examples/$CLOUD/partner.tfvars.example to partner.tfvars and fill it in." >&2; exit 2; }

if command -v tofu > /dev/null 2>&1; then TF=tofu; elif command -v terraform > /dev/null 2>&1; then TF=terraform; else
  echo "Install OpenTofu (https://opentofu.org/docs/intro/install/) or Terraform first." >&2
  exit 2
fi

# Reads one plain string setting from partner.tfvars.
tfvar() {
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"\(.*\)\"[[:space:]]*\$/\1/p" "$TFVARS" | head -1
}

need() { command -v "$1" > /dev/null 2>&1 || { echo "Install the $1 CLI first." >&2; exit 2; }; }

DIR="examples/$CLOUD"
BACKEND=()

# A random suffix keeps the state bucket name unguessable; it is created on the first run and kept in .deploy-suffix.
SUFFIX_FILE="$PWD/.deploy-suffix"
if [ ! -s "$SUFFIX_FILE" ]; then
  od -An -tx1 -N6 /dev/urandom | tr -d ' \n' > "$SUFFIX_FILE"
  chmod 600 "$SUFFIX_FILE"
fi
SUFFIX="$(cat "$SUFFIX_FILE")"

case "$CLOUD" in
  gcp)
    need gcloud
    PROJECT="$(tfvar project_id)"
    REGION="$(tfvar region)"
    REGION="${REGION:-us-central1}"
    [ -n "$PROJECT" ] || { echo "project_id is missing from $TFVARS" >&2; exit 2; }
    BUCKET="$PROJECT-$NAME-tfstate-$SUFFIX"
    PROJECT_NUMBER="$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')"
    if OWNER="$(gcloud storage buckets describe "gs://$BUCKET" --format='value(project_number)' 2> /dev/null)"; then
      [ "$OWNER" = "$PROJECT_NUMBER" ] || { echo "Bucket gs://$BUCKET belongs to another project ($OWNER); refusing to use it." >&2; exit 1; }
    else
      gcloud storage buckets create "gs://$BUCKET" --project "$PROJECT" --location "$REGION" \
        --uniform-bucket-level-access --public-access-prevention
      gcloud storage buckets update "gs://$BUCKET" --project "$PROJECT" --versioning
    fi
    BACKEND=(-backend-config="bucket=$BUCKET" -backend-config="prefix=$NAME")
    ;;
  aws)
    need aws
    REGION="$(tfvar region)"
    REGION="${REGION:-us-east-1}"
    ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
    BUCKET="$NAME-tfstate-$ACCOUNT-$SUFFIX"
    # --expected-bucket-owner makes the check fail for a bucket in another account; creating over one that exists elsewhere then fails too.
    if ! aws s3api head-bucket --bucket "$BUCKET" --expected-bucket-owner "$ACCOUNT" > /dev/null 2>&1; then
      if [ "$REGION" = "us-east-1" ]; then
        aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" > /dev/null
      else
        aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" --create-bucket-configuration "LocationConstraint=$REGION" > /dev/null
      fi
      aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
      aws s3api put-bucket-encryption --bucket "$BUCKET" \
        --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
      aws s3api put-public-access-block --bucket "$BUCKET" \
        --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    fi
    BACKEND=(-backend-config="bucket=$BUCKET" -backend-config="key=$NAME/terraform.tfstate" -backend-config="region=$REGION" -backend-config="use_lockfile=true")
    ;;
  azure)
    need az
    SUB="$(tfvar subscription_id)"
    [ -n "$SUB" ] || SUB="$(az account show --query id --output tsv)"
    REGION="$(tfvar region)"
    REGION="${REGION:-eastus}"
    RG="$NAME-tfstate"
    SA="cltf$(printf '%s' "$SUB$SUFFIX" | shasum | cut -c1-16)"
    az group create --subscription "$SUB" --name "$RG" --location "$REGION" > /dev/null
    if ! az storage account show --subscription "$SUB" --resource-group "$RG" --name "$SA" > /dev/null 2>&1; then
      az storage account create --subscription "$SUB" --resource-group "$RG" --name "$SA" --location "$REGION" \
        --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false > /dev/null
      az storage account blob-service-properties update --subscription "$SUB" --resource-group "$RG" --account-name "$SA" \
        --enable-versioning true > /dev/null
    fi
    az storage container create --subscription "$SUB" --account-name "$SA" --name tfstate --auth-mode login > /dev/null
    BACKEND=(-backend-config="resource_group_name=$RG" -backend-config="storage_account_name=$SA" -backend-config="container_name=tfstate" -backend-config="key=$NAME.tfstate" -backend-config="subscription_id=$SUB" -backend-config="use_azuread_auth=true")
    ;;
  docker)
    need docker
    ;;
esac

"$TF" -chdir="$DIR" init -input=false "${BACKEND[@]+"${BACKEND[@]}"}"
"$TF" -chdir="$DIR" "$ACTION" -input=false -var-file="$TFVARS"

if [ "$ACTION" = "apply" ]; then
  echo
  echo "Create these DNS records at your DNS host:"
  "$TF" -chdir="$DIR" output dns_records
  echo
  echo "When the records resolve, check:  $("$TF" -chdir="$DIR" output -raw ready_url)"
  echo "Then open $("$TF" -chdir="$DIR" output -raw client_url) and sign in with your super_admin_email account."
fi
