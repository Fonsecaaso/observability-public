#!/bin/bash
set -e

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
echo "ROOT_DIR is: $ROOT_DIR"

# docker buildx rm multiarch  
docker buildx create --use --name multiarch || true
docker buildx use multiarch

# CONFIGURE
ACCOUNT_ID=<aws_account_id>
REGION=us-east-1
REPO_BASE=$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com
AWS_REGION="us-east-1"
AWS_PROFILE="personal-account"


build_and_push() {
  local dir="$1"
  local image="$2"

  echo "--- Building $image (linux/amd64) ---"
  docker buildx build \
    --platform linux/amd64 \
    -t "$image:latest" \
    "$dir" \
    --push
}

AWS_ACCOUNT_ID=<aws_account_id>
REGION=us-east-1

aws ecr get-login-password --region $REGION --profile personal-account \
  | docker login --username AWS --password-stdin "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"

build_and_push "$ROOT_DIR/grafana" "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com/grafana"
build_and_push "$ROOT_DIR/prometheus" "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com/prometheus"
build_and_push "$ROOT_DIR/loki" "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com/loki"
build_and_push "$ROOT_DIR/tempo" "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com/tempo"
build_and_push "$ROOT_DIR/otel-collector" "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com/otel-collector"
build_and_push "$ROOT_DIR/nginx" "$AWS_ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com/nginx-observability"

echo "DONE! Multi-arch images pushed."
