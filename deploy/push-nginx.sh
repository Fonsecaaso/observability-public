#!/bin/bash

set -e

AWS_PROFILE="personal-account"
AWS_REGION="us-east-1"
ACCOUNT_ID="<aws_account_id>"

REPO_NAME="nginx-observability"
IMAGE="$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com/$REPO_NAME:latest"

echo "→ Logging in to ECR..."
aws ecr get-login-password --region $AWS_REGION --profile $AWS_PROFILE \
  | docker login --username AWS --password-stdin $ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

echo "→ Ensuring ECR repo exists..."
aws ecr describe-repositories --repository-names $REPO_NAME --region $AWS_REGION --profile $AWS_PROFILE >/dev/null 2>&1 \
  || aws ecr create-repository --repository-name $REPO_NAME --region $AWS_REGION --profile $AWS_PROFILE

echo "→ Building image..."
docker build --platform linux/amd64 -t nginx-observability ./../nginx

echo "→ Tagging image..."
docker tag nginx-observability:latest $IMAGE

echo "→ Pushing image..."
docker push $IMAGE

echo "→ Done!"
