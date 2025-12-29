# Deploy da Stack de Observabilidade na AWS ECS

Este guia detalha como fazer deploy da stack de observabilidade na AWS usando ECS Fargate com persistência em S3 e EFS.

## Arquitetura de Persist

ência

| Serviço | Storage | Onde | Por Quê |
|---------|---------|------|---------|
| **Grafana** | Postgres RDS | RDS Multi-AZ | Dashboards, usuários, configs - HA + backups automáticos |
| **Prometheus** | EFS | `/prometheus` | Métricas TSDB - precisa de filesystem |
| **Loki** | S3 | `s3://<bucket>/` | Logs (chunks) - 90% mais barato, durabilidade 11 9's |
| **Tempo** | S3 | `s3://<bucket>/` | Traces - S3 nativo, escalável, econômico |

## Pré-requisitos

### 1. Criar S3 Buckets

```bash
# Bucket para Loki (logs)
aws s3 mb s3://<your-loki-bucket-name> --region us-east-1

# Bucket para Tempo (traces)
aws s3 mb s3://<your-tempo-bucket-name> --region us-east-1

# Configurar lifecycle policies (opcional - economizar custos)
aws s3api put-bucket-lifecycle-configuration \
  --bucket <your-loki-bucket-name> \
  --lifecycle-configuration file://loki-lifecycle.json
```

**loki-lifecycle.json** (exemplo):
```json
{
  "Rules": [
    {
      "Id": "TransitionToIA",
      "Status": "Enabled",
      "Transitions": [
        {
          "Days": 30,
          "StorageClass": "STANDARD_IA"
        },
        {
          "Days": 90,
          "StorageClass": "GLACIER"
        }
      ],
      "Expiration": {
        "Days": 365
      }
    }
  ]
}
```

### 2. Criar RDS Postgres para Grafana

```bash
aws rds create-db-instance \
  --db-instance-identifier observability-grafana \
  --db-instance-class db.t3.micro \
  --engine postgres \
  --engine-version 15.4 \
  --master-username grafana \
  --master-user-password <SENHA_SEGURA> \
  --allocated-storage 20 \
  --db-name grafana \
  --vpc-security-group-ids sg-xxxxx \
  --db-subnet-group-name default \
  --backup-retention-period 7 \
  --preferred-backup-window "03:00-04:00" \
  --multi-az \
  --storage-encrypted \
  --publicly-accessible false
```

### 3. Criar EFS para Prometheus

```bash
# Criar File System
aws efs create-file-system \
  --performance-mode generalPurpose \
  --throughput-mode bursting \
  --encrypted \
  --tags Key=Name,Value=observability-prometheus \
  --region us-east-1

# Criar Mount Targets (uma por subnet)
aws efs create-mount-target \
  --file-system-id <efs_file_system_id> \
  --subnet-id subnet-0d840e839344ad29a \
  --security-groups sg-03912536dade39a55

subnet-0d840e839344ad29a
subnet-0bd2651cfac4d5c07

# Criar diretório para Prometheus
aws efs create-access-point \
  --file-system-id <efs_file_system_id> \
  --posix-user Uid=65534,Gid=65534 \
  --root-directory "Path=/prometheus,CreationInfo={OwnerUid=65534,OwnerGid=65534,Permissions=755}"
```

### 4. Criar Secrets no Secrets Manager

```bash
# Senha do admin do Grafana
aws secretsmanager create-secret \
  --name observability/grafana/admin-password \
  --secret-string "GrafanaT0p!" \
  --region us-east-1

# Senha do banco do Grafana
aws secretsmanager create-secret \
  --name observability/grafana/db-password \
  --secret-string "<SENHA_RDS>" \
  --region us-east-1
```

### 5. Configurar IAM Task Role

Criar policy `observability-task-policy.json`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:PutObject",
        "s3:GetObject",
        "s3:DeleteObject",
        "s3:ListBucket"
      ],
      "Resource": [
        "arn:aws:s3:::<your-loki-bucket-name>/*",
        "arn:aws:s3:::<your-loki-bucket-name>",
        "arn:aws:s3:::<your-tempo-bucket-name>/*",
        "arn:aws:s3:::<your-tempo-bucket-name>"
      ]
    },
    {
      "Effect": "Allow",
      "Action": [
        "elasticfilesystem:ClientMount",
        "elasticfilesystem:ClientWrite"
      ],
      "Resource": "arn:aws:elasticfilesystem:*:*:file-system/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetSecretValue"
      ],
      "Resource": [
        "arn:aws:secretsmanager:*:*:secret:observability/*"
      ]
    }
  ]
}
```

Aplicar policy:
```bash
aws iam put-role-policy \
  --role-name ecsTaskRole \
  --policy-name observability-task-policy \
  --policy-document file://observability-task-policy.json
```

## Build e Push de Imagens

### 1. Autenticar no ECR

```bash
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin <ACCOUNT-ID>.dkr.ecr.us-east-1.amazonaws.com
```

### 2. Criar Repositórios ECR

```bash
aws ecr create-repository --repository-name observability-grafana --region us-east-1
aws ecr create-repository --repository-name observability-prometheus --region us-east-1
aws ecr create-repository --repository-name observability-loki --region us-east-1
aws ecr create-repository --repository-name observability-tempo --region us-east-1
aws ecr create-repository --repository-name observability-otel --region us-east-1
```

### 3. Build e Push (script automatizado)

Criar `deploy/push-all.sh`:

```bash
#!/bin/bash

ACCOUNT_ID="<YOUR_ACCOUNT_ID>"
REGION="us-east-1"
ECR_REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

# Autenticar
aws ecr get-login-password --region ${REGION} | docker login --username AWS --password-stdin ${ECR_REGISTRY}

# Build e push de cada serviço
services=("grafana" "prometheus" "loki" "tempo" "otel-collector")

for service in "${services[@]}"; do
  echo "Building ${service}..."

  if [ "${service}" = "otel-collector" ]; then
    IMAGE_NAME="observability-otel"
  else
    IMAGE_NAME="observability-${service}"
  fi

  docker build -t ${IMAGE_NAME}:latest ./${service}/
  docker tag ${IMAGE_NAME}:latest ${ECR_REGISTRY}/${IMAGE_NAME}:latest
  docker push ${ECR_REGISTRY}/${IMAGE_NAME}:latest

  echo "✅ ${service} pushed successfully"
done

echo "🎉 All images pushed!"
```

Executar:
```bash
chmod +x deploy/push-all.sh
./deploy/push-all.sh
```

## Configurar Task Definition

### 1. Atualizar Placeholders

No arquivo `aws/task-definition.json`, substituir:

- `<ACCOUNT-ID>` → Seu AWS Account ID
- `<REGION>` → Região (ex: `us-east-1`)
- `<EFS_ID>` → ID do EFS criado (ex: `fs-xxxxx`)
- `<RDS_ENDPOINT>` → Endpoint do RDS (ex: `observability-grafana.xxxxx.us-east-1.rds.amazonaws.com`)
- `<LOKI_S3_BUCKET>` → Nome do bucket Loki (ex: `your-org-observability-loki-prod`)
- `<TEMPO_S3_BUCKET>` → Nome do bucket Tempo (ex: `your-org-observability-tempo-prod`)

### 2. Registrar Task Definition

```bash
aws ecs register-task-definition \
  --cli-input-json file://aws/task-definition.json \
  --region us-east-1
```

## Criar Cluster e Service

### 1. Criar Cluster ECS

```bash
aws ecs create-cluster \
  --cluster-name observability-cluster \
  --region us-east-1
```

### 2. Criar Service

```bash
aws ecs create-service \
  --cluster observability-cluster \
  --service-name observability-stack \
  --task-definition observability-stack:1 \
  --desired-count 1 \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-xxxxx,subnet-yyyyy],securityGroups=[sg-xxxxx],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=arn:aws:elasticloadbalancing:...,containerName=grafana,containerPort=3000" \
  --region us-east-1
```

## Configurar Load Balancer

### Application Load Balancer (ALB)

1. **Target Group Grafana** (porta 3000)
   - Health Check: `/api/health`
   - Path pattern: `/observability/grafana/*`

2. **Target Group Prometheus** (porta 9090) - Opcional, geralmente interno
   - Health Check: `/-/healthy`

3. **Target Group Loki** (porta 3100) - Apenas interno
4. **Target Group Tempo** (porta 3200) - Apenas interno

### Regras de Roteamento

```
HTTPS:443
├─ /observability/grafana/*  → grafana:3000
├─ /observability/prometheus/* → prometheus:9090 (opcional)
└─ /* → default (sua aplicação principal)
```

## Monitoramento e Logs

### CloudWatch Logs

Todos os containers enviam logs para `/ecs/observability`:

```bash
# Ver logs do Grafana
aws logs tail /ecs/observability --follow --filter-pattern="grafana"

# Ver logs do Prometheus
aws logs tail /ecs/observability --follow --filter-pattern="prometheus"
```

### CloudWatch Alarms

Criar alarmes para:

```bash
# EFS - Burst Credit Balance
aws cloudwatch put-metric-alarm \
  --alarm-name observability-efs-burst-credits-low \
  --alarm-description "EFS burst credits below threshold" \
  --metric-name BurstCreditBalance \
  --namespace AWS/EFS \
  --statistic Average \
  --period 300 \
  --evaluation-periods 2 \
  --threshold 100000000000 \
  --comparison-operator LessThanThreshold \
  --dimensions Name=FileSystemId,Value=fs-xxxxx

# RDS - CPU
aws cloudwatch put-metric-alarm \
  --alarm-name observability-rds-cpu-high \
  --metric-name CPUUtilization \
  --namespace AWS/RDS \
  --statistic Average \
  --period 300 \
  --evaluation-periods 2 \
  --threshold 80 \
  --comparison-operator GreaterThanThreshold \
  --dimensions Name=DBInstanceIdentifier,Value=observability-grafana
```

## Backup e Disaster Recovery

### RDS Backups

Configurado automaticamente:
- Snapshots automáticos diários (retention: 7 dias)
- Point-in-time recovery habilitado

### S3 Backups

```bash
# Habilitar versionamento (recomendado)
aws s3api put-bucket-versioning \
  --bucket <your-loki-bucket-name> \
  --versioning-configuration Status=Enabled

# Configurar replicação cross-region (opcional)
aws s3api put-bucket-replication \
  --bucket <your-loki-bucket-name> \
  --replication-configuration file://replication-config.json
```

### EFS Backups

```bash
# Criar backup plan
aws backup create-backup-plan \
  --backup-plan file://efs-backup-plan.json

# Associar recurso
aws backup create-backup-selection \
  --backup-plan-id <plan-id> \
  --backup-selection file://efs-backup-selection.json
```

## Custos Estimados (us-east-1)

| Recurso | Especificação | Custo Mensal |
|---------|---------------|--------------|
| **ECS Fargate** | 1 vCPU, 4GB RAM (24/7) | ~$30 |
| **RDS Postgres** | db.t3.micro Multi-AZ | ~$30 |
| **EFS** | 10GB Standard + 1 GB/s throughput | ~$3-5 |
| **S3** | 100GB Standard (Loki+Tempo) | ~$2.30 |
| **ALB** | 1 ALB + tráfego | ~$20 |
| **CloudWatch Logs** | 10GB ingest + storage | ~$5 |
| **Data Transfer** | Varia | ~$5-20 |
| **TOTAL** | | **~$95-110/mês** |

**Otimizações:**
- Use S3 Intelligent-Tiering para Loki/Tempo (economiza ~40%)
- Configure EFS Infrequent Access após 30 dias
- Use Savings Plans para Fargate (economiza até 50%)

## Troubleshooting

### Loki não consegue acessar S3

```bash
# Verificar permissões IAM
aws iam get-role-policy --role-name ecsTaskRole --policy-name observability-task-policy

# Verificar logs
aws logs tail /ecs/observability --follow --filter-pattern="loki" | grep -i "s3\|error"
```

### Tempo não salva traces

```bash
# Verificar se bucket existe
aws s3 ls s3://<your-tempo-bucket-name>/

# Verificar permissões
aws s3api get-bucket-policy --bucket <your-tempo-bucket-name>

# Logs
docker logs tempo | grep -i "s3\|error"
```

### Grafana não conecta no RDS

```bash
# Testar conectividade
aws rds describe-db-instances --db-instance-identifier observability-grafana

# Verificar security groups
aws ec2 describe-security-groups --group-ids sg-xxxxx

# Verificar secrets
aws secretsmanager get-secret-value --secret-id observability/grafana/db-password
```

### Prometheus não monta EFS

```bash
# Verificar EFS mount targets
aws efs describe-mount-targets --file-system-id fs-xxxxx

# Verificar security groups permitem NFS (porta 2049)
# Verificar task role tem permissões elasticfilesystem:Client*
```

## Atualizações

### Atualizar Imagens

```bash
# Build nova versão
./deploy/push-all.sh

# Forçar novo deploy
aws ecs update-service \
  --cluster observability-cluster \
  --service observability-stack \
  --force-new-deployment
```

### Atualizar Task Definition

```bash
# Registrar nova versão
aws ecs register-task-definition --cli-input-json file://aws/task-definition.json

# Atualizar service
aws ecs update-service \
  --cluster observability-cluster \
  --service observability-stack \
  --task-definition observability-stack:2
```

## Checklist de Deploy

- [ ] S3 buckets criados (loki-prod, tempo-prod)
- [ ] RDS Postgres criado e acessível
- [ ] EFS criado com mount targets
- [ ] Secrets criados no Secrets Manager
- [ ] IAM roles configurados com permissões
- [ ] Security groups permitem tráfego entre serviços
- [ ] ECR repositories criados
- [ ] Imagens buildadas e pushed para ECR
- [ ] Task definition atualizada com valores reais
- [ ] Task definition registrada no ECS
- [ ] Cluster ECS criado
- [ ] Service ECS criado e rodando
- [ ] ALB configurado com target groups
- [ ] DNS/Route53 apontando para ALB
- [ ] CloudWatch Alarms configurados
- [ ] Backups configurados (RDS, EFS, S3)
- [ ] Teste de acesso ao Grafana
- [ ] Datasources validados no Grafana

## Referências

- [ECS Task Definitions](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definitions.html)
- [Loki S3 Configuration](https://grafana.com/docs/loki/latest/configuration/)
- [Tempo S3 Backend](https://grafana.com/docs/tempo/latest/configuration/)
- [EFS for ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/efs-volumes.html)
