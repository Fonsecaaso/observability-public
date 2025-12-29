# GitHub Actions Setup

This document explains how to configure GitHub Actions for automatic deployment of the observability stack.

## Prerequisites

1. GitHub Repository
2. AWS Account with permissions for ECS, ECR and IAM
3. ECS Cluster and Service already created
4. AWS IAM User with programmatic access

## IAM User Configuration for GitHub Actions

### 1. Create IAM User (or use existing)

In AWS Console, go to IAM > Users:

1. Create a new user or use an existing one
2. Attach the following policies (or create a custom policy with these permissions)

### 2. Required IAM Permissions

The IAM user needs the following permissions:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ecr:GetAuthorizationToken",
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer",
        "ecr:PutImage",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:BatchGetImage"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecs:RegisterTaskDefinition",
        "ecs:DescribeTaskDefinition",
        "ecs:DescribeServices",
        "ecs:UpdateService",
        "ecs:ListTasks",
        "ecs:DescribeTasks"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "iam:PassRole"
      ],
      "Resource": [
        "arn:aws:iam::<aws_account_id>:role/ecsTaskRole",
        "arn:aws:iam::<aws_account_id>:role/ecsTaskExecutionRole"
      ]
    }
  ]
}
```

### 3. Create Access Keys

1. Go to IAM > Users > [Your User] > Security credentials
2. Click "Create access key"
3. Choose "Application running outside AWS"
4. Copy the **Access Key ID** and **Secret Access Key**
5. ⚠️ **Store them securely** - the secret key is only shown once!

## GitHub Repository Configuration

### Add Secrets to GitHub

1. Go to your repository on GitHub
2. Settings > Secrets and variables > Actions
3. Click "New repository secret"
4. Add the following secrets:

**Secret 1:**
- **Name**: `AWS_ACCESS_KEY_ID`
- **Value**: Your AWS Access Key ID

**Secret 2:**
- **Name**: `AWS_SECRET_ACCESS_KEY`
- **Value**: Your AWS Secret Access Key

## How It Works

The `deploy-production.yml` workflow runs automatically when:

1. **Push to main**: Any direct commit to the main branch
2. **PR Merge**: When a PR is merged into main
3. **Manual**: Via workflow_dispatch in GitHub Actions

### Deployment Steps

1. **Docker Image Build**: All images are built in parallel with caching
2. **Push to ECR**: Images are sent to Amazon ECR
3. **Task Definition Registration**: New task version is registered
4. **Deploy to ECS**: Service is updated with forced new deployment
5. **Verification**: Waits for deployment to complete and verifies status

## Testing the Workflow

To test manually:

1. Go to Actions on GitHub
2. Select "Deploy Observability Stack to Production"
3. Click "Run workflow"
4. Select the `main` branch
5. Click "Run workflow"

## Monitoring

You can track deployments at:

- **GitHub Actions**: Repository "Actions" tab
- **AWS ECS Console**: Cluster > Service > Deployments
- **CloudWatch Logs**: `/ecs/observability` log group

## Troubleshooting

### Error: "AccessDenied" on ECR
- Verify that the IAM user has ECR permissions
- Confirm that the secrets are correctly configured in GitHub

### Error: "Unable to authenticate"
- Check the `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` secrets
- Verify that the access keys are active and not expired

### Deployment doesn't complete
- Check container health checks in ECS
- Review logs in CloudWatch: `/ecs/observability`
- Verify security groups and subnets

## Rollback

If you need to rollback to a previous version:

```bash
# List task definitions
aws ecs list-task-definitions --family-prefix observability-stack

# Rollback to a specific version
aws ecs update-service \
  --cluster tiny-url-cluster \
  --service observability-stack-service \
  --task-definition observability-stack:VERSION_NUMBER \
  --force-new-deployment
```

## Security Best Practices

1. **Rotate Access Keys**: Regularly rotate your AWS access keys
2. **Least Privilege**: Only grant the minimum required permissions
3. **Monitor Usage**: Review CloudTrail logs for API activity
4. **Use Secrets**: Never commit AWS credentials to the repository