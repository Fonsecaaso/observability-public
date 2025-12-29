#!/bin/bash

AWS_PROFILE=personal-account
AWS_REGION=us-east-1

echo "→ Registering new task definition..."
aws ecs register-task-definition \
  --cli-input-json file://observability-task.json \
  --profile $AWS_PROFILE \
  --region $AWS_REGION

echo "→ Updating service..."
aws ecs update-service \
  --cluster tiny-url-cluster \
  --service observability-stack-service \
  --force-new-deployment \
  --profile $AWS_PROFILE \
  --region $AWS_REGION

echo "→ Done!"
