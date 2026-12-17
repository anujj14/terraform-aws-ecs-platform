# terraform-aws-ecs-platform

Modular 3-tier AWS platform built with **Terraform**, hosting a burn-after-reading pastebin written in **Go** on **ECS Fargate** and **RDS PostgreSQL**. Designed to run locally against [Floci](https://github.com/hectorvent/floci) (AWS emulator) for zero-cost iteration and deploy to real AWS without changing module code.

![CI](https://github.com/anujj14/terraform-aws-ecs-platform/actions/workflows/ci.yaml/badge.svg)

---

## Architecture

```mermaid
flowchart LR
    User([Browser / Client]) -->|HTTP :80| ALB[Application Load Balancer<br/>Public Subnets · 2 AZs]
    ALB -->|HTTP :8080<br/>GET /health| ECS[ECS Fargate Service<br/>Private Subnets · No Public IP]
    ECS -->|TCP :5432<br/>SG-to-SG| RDS[(RDS PostgreSQL 16<br/>Private Subnets)]
    SM[AWS Secrets Manager<br/>DB_CREDENTIALS] -.->|Injected at task start<br/>Execution Role| ECS
    ECS -.->|JSON stdout| CW[CloudWatch Logs<br/>/ecs/ecs-platform-env]
```

### Security & Networking Highlights
* **Strict tier isolation:** Only the ALB sits in public subnets. ECS tasks (`assign_public_ip = false`) and RDS run in private subnets across two Availability Zones.
* **Security-group chaining:** Inbound rules reference upstream security group IDs (`ALB SG → ECS SG → RDS SG`) instead of hardcoded IPs.
* **Least-privilege IAM separation:** The **ECS Task Execution Role** is scoped solely to pulling images, writing logs, and reading the specific `db-credentials` secret ARN; the **ECS Task Role** is isolated for runtime application permissions.
* **No hardcoded secrets:** RDS credentials are stored in AWS Secrets Manager and injected into the container as `DB_CREDENTIALS` at launch.

---

## Repository Structure

```text
.
├── app/                     # Go HTTP API + embedded UI + multi-stage distroless Dockerfile
├── bootstrap/               # Remote S3 state bucket provisioning
├── modules/
│   ├── vpc/                 # VPC, public/private subnets across 2 AZs, IGW, route tables, SGs
│   ├── rds/                 # PostgreSQL 16 instance, subnet group, Secrets Manager secret
│   ├── iam/                 # ECS Task Execution Role & Task Role
│   └── ecs/                 # ALB, target group, listener, ECS cluster, Fargate task & service, logs
├── envs/
│   ├── dev/                 # Single-AZ, 1 Fargate replica (state: dev/terraform.tfstate)
│   └── prod/                # Multi-AZ, 2 Fargate replicas (state: prod/terraform.tfstate)
└── .github/workflows/       # Terraform fmt/validate, Go/Docker build, and Trivy IaC scan
```

---

## Environment Comparison

| Setting | `envs/dev` | `envs/prod` |
|---|---|---|
| **Remote State Key** | `dev/terraform.tfstate` | `prod/terraform.tfstate` |
| **VPC CIDR** | `10.0.0.0/16` | `10.1.0.0/16` |
| **RDS Instance / HA** | `db.t4g.micro` (`multi_az = false`) | `db.t4g.small` (`multi_az = true`) |
| **Secret Recovery Window** | `0` days | `7` days |
| **ECS Fargate Tasks** | `1` task (`256` CPU / `512` MiB) | `2` tasks (`512` CPU / `1024` MiB) |
| **CloudWatch Log Retention** | `7` days | `30` days |

---

## Application (`app/`)

A lightweight burn-after-reading pastebin built with Go's standard `net/http` router and `pgxpool`:

* **Atomic burn-after-reading:** Reads use `SELECT ... FOR UPDATE` inside a PostgreSQL transaction and delete the row before committing, preventing race conditions on concurrent requests.
* **Single-binary UI:** Embeds a standalone HTML/CSS/JS frontend via `//go:embed index.html` with a manual reveal step so link previews/bots do not burn secrets automatically.
* **Minimal container footprint:** Multi-stage build compiling a static binary (`CGO_ENABLED=0`) into `gcr.io/distroless/static-debian12:nonroot` (~15 MB, no shell, non-root).
* **Operational readiness:** `GET /health` pings PostgreSQL for ALB health checks, structured JSON logs (`log/slog`) stream to CloudWatch, and `SIGTERM` triggers graceful shutdown.

### API Endpoints
* `GET /` — Embedded web UI
* `GET /health` — Database connectivity check (`200 {"status":"ok"}`)
* `POST /pastes` — Create a paste (`{"content":"...","burn_after_read":true}`)
* `GET /pastes/{id}` — Retrieve (and burn if enabled) a paste

---

## Running Locally (Floci + Podman)

1. **Build the container image:**
   ```bash
   podman build -t localhost/pastebin-api:dev ./app
   podman tag localhost/pastebin-api:dev localhost/pastebin-api:v1.0.0
   ```

2. **Bootstrap the S3 remote state backend:**
   ```bash
   cd bootstrap
   terraform init && terraform apply
   ```

3. **Deploy `dev` (or `prod`):**
   ```bash
   cd ../envs/dev
   terraform init && terraform apply
   ```

4. **Access the app through the ALB:**
   ```bash
   echo "http://$(terraform output -raw alb_dns_name):8080"
   ```
   *(Local Floci maps ALB port `80` to host port `8080`; on real AWS, use the ALB DNS name directly on port `80`.)*

---

## CI Pipeline

Every push and pull request to `main` runs `.github/workflows/ci.yaml`:
* **Terraform:** `terraform fmt -check -recursive` and `terraform validate` across `bootstrap`, `envs/dev`, and `envs/prod`.
* **Application:** `go vet`, `go build`, and `docker build` verification for the distroless image.
* **Security:** Trivy IaC misconfiguration scan across all Terraform modules.
