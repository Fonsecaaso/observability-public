# Observability Stack

Complete observability stack with Grafana, Prometheus, Loki, Tempo and OpenTelemetry Collector.

## Included Services

- **Grafana** (port 3000): Visualization and dashboards
- **Prometheus** (port 9090): Metrics
- **Loki** (port 3100): Logs
- **Tempo** (port 3200): Distributed traces
- **OTEL Collector** (port 4318): OpenTelemetry telemetry collector

## Prerequisites

- Docker
- Docker Compose

## Running Locally

### 1. Start all services

```bash
docker-compose up -d
```

### 2. Check services status

```bash
docker-compose ps
```

### 3. Access Grafana

Open your browser at: http://localhost:3000

**Default credentials:**
- Username: `admin`
- Password: `admin`

## Important Configurations

### Grafana

Grafana is configured for local environment with:
- **Migrations disabled**: `GF_DATABASE_SKIP_MIGRATIONS=true`
- **Unified Alerting disabled**: `GF_UNIFIED_ALERTING_ENABLED=false`
- Pre-configured datasources (Prometheus, Loki, Tempo)

### Datasources

Datasources are automatically provisioned:

| Name | Type | URL |
|------|------|-----|
| Prometheus | prometheus | http://prometheus:9090 |
| Loki | loki | http://loki:3100 |
| Tempo | tempo | http://tempo:3200 |

### OTEL Collector

The OpenTelemetry Collector is configured to:
- Receive traces via OTLP HTTP on port 4318
- Export traces to Tempo
- Automatically add service metadata

## Send Test Traces

You can send traces to the OTEL Collector using:

```bash
curl -X POST http://localhost:4318/v1/traces \
  -H "Content-Type: application/json" \
  -d '{
    "resourceSpans": [{
      "resource": {
        "attributes": [{
          "key": "service.name",
          "value": {"stringValue": "test-service"}
        }]
      },
      "scopeSpans": [{
        "spans": [{
          "traceId": "5b8aa5a2d2c872e8321cf37308d69df2",
          "spanId": "051581bf3cb55c13",
          "name": "test-span",
          "kind": 1,
          "startTimeUnixNano": "1000000000000000000",
          "endTimeUnixNano": "1000000001000000000"
        }]
      }]
    }]
  }'
```

## Useful Commands

### View logs from a specific service

```bash
docker-compose logs -f grafana
docker-compose logs -f prometheus
docker-compose logs -f loki
docker-compose logs -f tempo
docker-compose logs -f otel-collector
```

### Stop all services

```bash
docker-compose down
```

### Stop and remove volumes (clean data)

```bash
docker-compose down -v
```

### Restart a specific service

```bash
docker-compose restart grafana
```

## Network Architecture

All services are on the same Docker network `observability` (subnet: 172.28.0.0/16):

```
┌─────────────────────────────────────────────────────────────┐
│                  Network: observability                     │
│                  Subnet: 172.28.0.0/16                      │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│  Prometheus (172.28.0.2:9090)  ──▶  Grafana (172.28.0.5)  │
│  Loki (172.28.0.4:3100)        ──▶  Grafana (172.28.0.5)  │
│  Tempo (172.28.0.3:3200)       ──▶  Grafana (172.28.0.5)  │
│  OTEL Collector (172.28.0.6)   ──▶  Tempo (:4317)         │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

**Benefits:**
- All containers communicate using DNS names (e.g., `http://prometheus:9090`)
- Network isolation from host
- Custom subnet for easier troubleshooting

## File Structure

```
.
├── docker-compose.yml              # Service orchestration
├── grafana/
│   ├── grafana.ini                 # Grafana configuration
│   └── provisioning/
│       ├── datasources/            # Pre-configured datasources
│       │   └── datasources.yml
│       └── dashboards/             # Pre-configured dashboards
│           └── dashboard.yml
├── prometheus/
│   └── prometheus.yml              # Prometheus configuration
├── loki/
│   └── loki.yaml                   # Loki configuration
├── tempo/
│   └── tempo.yaml                  # Tempo configuration
└── otel-collector/
    └── otel.yaml                   # OTEL Collector configuration
```

### Verify Network Connectivity

To verify that all services are on the same network:

```bash
# List containers and their IPs on the observability network
docker network inspect observability --format '{{range .Containers}}{{.Name}}: {{.IPv4Address}}
{{end}}'

# Test DNS resolution from within a container
docker exec grafana sh -c "getent hosts prometheus loki tempo"

# Test connectivity between containers
docker exec grafana wget -q -O- http://prometheus:9090/-/healthy
docker exec grafana wget -q -O- http://loki:3100/ready
docker exec grafana wget -q -O- http://tempo:3200/ready
```

## Health Checks

All services have health checks configured:

- **Prometheus**: http://localhost:9090/-/healthy
- **Loki**: http://localhost:3100/ready
- **Tempo**: http://localhost:3200/ready
- **Grafana**: http://localhost:3000/api/health
- **OTEL Collector**: http://localhost:13133/

## Troubleshooting

### Datasource not found error

If you see the error `Datasource provisioning error: data source not found`, check:

1. Prometheus, Loki and Tempo services are running
2. Health checks are passing
3. URLs in datasources use container names, not `localhost`

### Grafana won't start

If Grafana fails to start with migration errors:

1. Verify that the flag `GF_DATABASE_SKIP_MIGRATIONS=true` is configured
2. Clean volumes and restart: `docker-compose down -v && docker-compose up -d`

### Port already in use

If a port is already in use, you can change it in [docker-compose.yml](docker-compose.yml):

```yaml
ports:
  - "3001:3000"  # Changes Grafana port to 3001
```

## Environment Variables

You can create a `.env` file to customize credentials:

```bash
GRAFANA_ADMIN_USER=myuser
GRAFANA_ADMIN_PASSWORD=mypassword
```

## Connecting Other Containers to Observability Network

The `observability` network is accessible to other containers! Here are the ways to connect:

### **Method 1: Add to Existing docker-compose.yml**

Add your services to the same file:

```yaml
services:
  # ... existing observability services ...

  my-application:
    image: my-app:latest
    container_name: my-app
    networks:
      - observability  # Connect to the same network!
    environment:
      # Your services can access via DNS:
      - OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4318
      - PROMETHEUS_URL=http://prometheus:9090
      - LOKI_URL=http://loki:3100
    ports:
      - "8080:8080"
```

### **Method 2: Separate Docker Compose (External Network)**

If you have another project in a different folder:

```yaml
# docker-compose.yml for your application
version: '3.8'

services:
  my-app:
    image: my-app:latest
    networks:
      - observability
    environment:
      - OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4318

networks:
  observability:
    external: true  # ← Use existing network!
    name: observability
```

### **Method 3: Standalone Container via CLI**

For containers running outside docker-compose:

```bash
# Connect new container to network
docker run -d \
  --name my-app \
  --network observability \
  -e OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4318 \
  my-image:latest

# Or connect existing container
docker network connect observability my-existing-container

# Disconnect container from network
docker network disconnect observability my-container
```

### **Verify Connectivity**

Test if your container can access the services:

```bash
# Test DNS and connectivity
docker exec your-container sh -c "ping -c 1 prometheus"
docker exec your-container curl http://prometheus:9090/-/healthy
docker exec your-container curl http://loki:3100/ready
docker exec your-container curl http://tempo:3200/ready
docker exec your-container curl http://otel-collector:13133/
```

## Application Integration

To integrate your application with this stack:

### Metrics (Prometheus)

Configure your application to expose metrics in Prometheus format and add a scrape config in [prometheus/prometheus.yml](prometheus/prometheus.yml):

```yaml
scrape_configs:
  - job_name: "my-app"
    static_configs:
      - targets: ["host.docker.internal:8080"]
```

### Traces (Tempo via OTEL)

Configure the OpenTelemetry SDK in your application:

```bash
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318
OTEL_SERVICE_NAME=my-app
```

### Logs (Loki)

Send logs to Loki using the HTTP endpoint:

```bash
curl -X POST http://localhost:3100/loki/api/v1/push \
  -H "Content-Type: application/json" \
  -d '{
    "streams": [{
      "stream": {"app": "my-app"},
      "values": [["'"$(date +%s)"'000000000", "my log message"]]
    }]
  }'
```

## Production Deployment (AWS ECS)

This stack is configured for automatic deployment to AWS ECS via GitHub Actions.

### Initial Setup

See the complete setup guide at [.github/SETUP.md](.github/SETUP.md).

**Summary of steps:**

1. Create IAM User with required permissions (ECR, ECS)
2. Generate AWS Access Keys
3. Add `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` secrets to GitHub repository
4. Push to `main` branch to trigger automatic deployment

### Automatic Deployment

Deployment happens automatically when:

- **Direct push to main**: Any commit to the main branch
- **PR Merge**: When a Pull Request is merged
- **Manual**: Via GitHub Actions interface

### Deployment Structure

```
┌─────────────────┐
│  GitHub Actions │
│   (Build & Push)│
└────────┬────────┘
         │
         ▼
┌─────────────────┐      ┌──────────────┐
│  Amazon ECR     │◀────▶│  Amazon ECS  │
│  (Images)       │      │  (Runtime)   │
└─────────────────┘      └──────┬───────┘
                                │
                                ▼
                    ┌────────────────────────┐
                    │ Observability Stack    │
                    │ - Grafana              │
                    │ - Prometheus           │
                    │ - Loki                 │
                    │ - Tempo                │
                    │ - OTEL Collector       │
                    │ - Nginx                │
                    └────────────────────────┘
```

### Manual Deployment Scripts

If you prefer to deploy manually:

```bash
# Build and push all images
cd deploy
./push-all.sh

# Update task definition and deploy
./update-task.sh
```

### Production Access

**Base URL**: `https://<your-domain>/observability/`

- **Grafana**: https://<your-domain>/observability/grafana/
- **Prometheus**: https://<your-domain>/observability/prometheus/
- **Loki**: https://<your-domain>/observability/loki/
- **Tempo**: https://<your-domain>/observability/tempo/
- **OTEL Collector**: https://<your-domain>/observability/otel/

### Deployment Monitoring

- **GitHub Actions**: Repository "Actions" tab
- **AWS ECS Console**: Cluster > observability-stack-service
- **CloudWatch Logs**: Log group `/ecs/observability`

### Rollback

To rollback a problematic deployment:

```bash
# List available versions
aws ecs list-task-definitions --family-prefix observability-stack

# Rollback to specific version
aws ecs update-service \
  --cluster tiny-url-cluster \
  --service observability-stack-service \
  --task-definition observability-stack:VERSION \
  --force-new-deployment
```

## License

This project is configured for local use and development.