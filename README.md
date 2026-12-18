# terraform-aws-ecs-platform

Modular 3-tier AWS platform built with **Terraform**, hosting a burn-after-reading pastebin written in **Go** on **ECS Fargate** and **RDS PostgreSQL**. Designed to run locally against [Floci](https://github.com/hectorvent/floci) (AWS emulator) for zero-cost iteration, with documented deltas required for real AWS.

[![CI](https://img.shields.io/github/actions/workflow/status/anujj14/terraform-aws-ecs-platform/ci.yaml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=CI&labelColor=18181b)](https://github.com/anujj14/terraform-aws-ecs-platform/actions/workflows/ci.yaml)
![Terraform](https://img.shields.io/badge/Terraform-1.11%2B-4f46e5?style=flat-square&logo=terraform&logoColor=white&labelColor=18181b)
![Go](https://img.shields.io/github/go-mod/go-version/anujj14/terraform-aws-ecs-platform?filename=app%2Fgo.mod&style=flat-square&logo=go&logoColor=white&label=Go&labelColor=18181b&color=27272a)
![Security](https://img.shields.io/badge/IaC%20Scan-Trivy-059669?style=flat-square&labelColor=18181b)
[![License](https://img.shields.io/github/license/anujj14/terraform-aws-ecs-platform?style=flat-square&label=License&labelColor=18181b&color=27272a)](./LICENSE)

---

## Architecture

```mermaid
%%{init: {"theme": "dark", "flowchart": {"nodeSpacing": 48, "rankSpacing": 48, "padding": 16}, "themeVariables": {"fontFamily": "Inter, -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "14px", "primaryTextColor": "#f4f4f5", "textColor": "#e4e4e7", "lineColor": "#71717a", "edgeLabelBackground": "#16161a"}}}%%
flowchart TB
    Client(["<b>Client</b><br/>Browser / HTTP"])

    subgraph VPC ["VPC · 2 AZs · dev 10.0/16 · prod 10.1/16"]
        ALB["<b>ALB</b><br/>Public Subnets · alb-sg"]
        ECS["<b>ECS Fargate · Go API</b><br/>Private · ecs-sg · 1–2 tasks"]
        RDS[("<b>RDS Postgres 16.4</b><br/>Private · rds-sg · 1–2 AZ")]
    end

    SM["<b>Secrets Manager</b><br/>db-credentials"]
    CW["<b>CloudWatch Logs</b><br/>/ecs/* · 7–30d"]

    Client -->|"HTTP :80 · IGW"| ALB
    ALB -->|":8080 · /health"| ECS
    ECS -->|":5432 · SG chain"| RDS

    SM -.->|"Exec Role · DB_CREDENTIALS"| ECS
    ECS -.->|"awslogs · JSON"| CW

    classDef neutral fill:#18181b,stroke:#3f3f46,stroke-width:1px,color:#f4f4f5
    classDef compute fill:#181a2c,stroke:#6366f1,stroke-width:1.5px,color:#f4f4f5
    classDef data fill:#13201b,stroke:#34d399,stroke-width:1.25px,color:#f4f4f5
    classDef control fill:#111113,stroke:#3f3f46,stroke-width:1px,stroke-dasharray:4 3,color:#e4e4e7

    class Client,ALB neutral
    class ECS compute
    class RDS data
    class SM,CW control

    style VPC fill:#0f0f12,stroke:#3f3f46,stroke-width:1px,color:#d4d4d8
    linkStyle default stroke:#71717a,stroke-width:1.5px
```

### Security & Networking Highlights
- **Strict tier isolation:** Only the ALB sits in public subnets (`drop_invalid_header_fields = true`, `map_public_ip_on_launch = false`). ECS tasks (`assign_public_ip = false`) and RDS run in private subnets across two Availability Zones.
- **Security-group chaining:** Ingress and egress rules reference peer security group IDs (`ALB SG → ECS SG → RDS SG`) instead of hardcoded IPs, with zero outbound egress on RDS.
- **Least-privilege IAM separation:** The **ECS Task Execution Role** is scoped solely to pulling images, writing logs, and reading the specific `db-credentials` secret ARN (enforced via variable validation); the **ECS Task Role** is isolated for runtime application permissions.
- **No hardcoded secrets:** RDS credentials are stored in AWS Secrets Manager and injected into the container as `DB_CREDENTIALS` at launch.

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

- **Atomic burn-after-reading:** Reads use `SELECT ... FOR UPDATE` inside a PostgreSQL transaction and delete the row before committing, preventing race conditions on concurrent requests.
- **Single-binary UI:** Embeds a standalone HTML/CSS/JS frontend via `//go:embed index.html` with a manual reveal step so link previews/bots do not burn secrets automatically.
- **Minimal container footprint:** Multi-stage build compiling a static binary (`CGO_ENABLED=0`) into `gcr.io/distroless/static-debian12:nonroot` (~15 MB, no shell, non-root).
- **Operational readiness:** `GET /health` pings PostgreSQL for ALB health checks, bounded startup retries handle database cold starts, `Cache-Control: no-store` prevents browser/proxy caching of burned pastes, structured JSON logs (`log/slog`) stream to CloudWatch, and `SIGTERM` triggers graceful shutdown.

### API Endpoints
- `GET /` — Embedded web UI
- `GET /health` — Database connectivity check (`200 {"status":"ok"}`)
- `POST /pastes` — Create a paste (`{"content":"...","burn_after_read":true}`)
- `GET /pastes/{id}` — Retrieve (and burn if enabled) a paste

---

## Local Emulation vs. Real AWS

This repository targets local validation against Floci. Deploying to a live AWS account requires three additions omitted locally to keep emulation lightweight and zero-cost:

- **Private subnet egress:** Add a NAT Gateway or VPC Interface Endpoints (`ecr.api`, `ecr.dkr`, `secretsmanager`, `logs`) plus an S3 Gateway Endpoint in `modules/vpc` so private Fargate tasks (`assign_public_ip = false`) can pull images and fetch secrets.
- **TLS termination:** Attach an ACM certificate, add an HTTPS `:443` ALB listener, and redirect `:80 → :443` in `modules/ecs` (removing the inline `# trivy:ignore:AVD-AWS-0054` comment).
- **Container registry:** Push the image to Amazon ECR and update `container_image` in `envs/{dev,prod}/main.tf` from `localhost/pastebin-api:*` to the ECR URI.

---

## Running Locally (Floci + Podman)

**Prerequisites:** Terraform `>= 1.11`, Podman/Docker, and [Floci](https://github.com/hectorvent/floci) running with ports `4566:4566` and `8080:80` exposed and `AWS_ENDPOINT_URL=http://localhost:4566` exported (`AWS_REGION=us-east-1`, dummy credentials).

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
   *(Local Floci maps ALB port `80` to host port `8080`; on real AWS with the current HTTP listener, use the ALB DNS name directly on port `80`.)*

---

## CI Pipeline

Every push and pull request to `main` runs `.github/workflows/ci.yaml`:
- **Terraform:** `terraform fmt -check -recursive` and `terraform validate` across `bootstrap`, `envs/dev`, and `envs/prod`.
- **Application:** `go vet`, `go build`, and `docker build` verification for the distroless image.
- **Security:** Blocking Trivy IaC misconfiguration scan (`HIGH`/`CRITICAL`, `exit-code: "1"`) across all Terraform modules, with resource-scoped inline `# trivy:ignore` comments documenting intentional local-emulation trade-offs.
