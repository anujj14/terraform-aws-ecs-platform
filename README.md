# terraform-aws-ecs-platform

3-tier AWS setup built with Terraform, running a burn-after-reading Go pastebin on ECS Fargate and RDS PostgreSQL 16 in `ap-south-1`.

[![CI](https://img.shields.io/github/actions/workflow/status/anujj14/terraform-aws-ecs-platform/ci.yaml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=CI&labelColor=18181b)](https://github.com/anujj14/terraform-aws-ecs-platform/actions/workflows/ci.yaml)
![Terraform](https://img.shields.io/badge/Terraform-1.11%2B-4f46e5?style=flat-square&logo=terraform&logoColor=white&labelColor=18181b)
![Go](https://img.shields.io/github/go-mod/go-version/anujj14/terraform-aws-ecs-platform?filename=app%2Fgo.mod&style=flat-square&logo=go&logoColor=white&label=Go&labelColor=18181b&color=27272a)
![Security](https://img.shields.io/badge/IaC%20Scan-Trivy-059669?style=flat-square&labelColor=18181b)
[![License](https://img.shields.io/github/license/anujj14/terraform-aws-ecs-platform?style=flat-square&label=License&labelColor=18181b&color=27272a)](./LICENSE)

## Architecture

```mermaid
%%{init: {"theme": "dark", "flowchart": {"nodeSpacing": 48, "rankSpacing": 48, "padding": 16}, "themeVariables": {"fontFamily": "Inter, -apple-system, BlinkMacSystemFont, sans-serif", "fontSize": "14px", "primaryTextColor": "#f4f4f5", "textColor": "#e4e4e7", "lineColor": "#71717a", "edgeLabelBackground": "#16161a"}}}%%
flowchart TB
    Client(["<b>Client</b><br/>HTTP :80"])

    subgraph VPC ["VPC · ap-south-1 · 2 AZs"]
        ALB["<b>ALB</b><br/>Public Subnets · alb-sg"]
        NAT["<b>NAT Gateway</b><br/>Public Subnet · EIP"]
        ECS["<b>ECS Fargate · Go API</b><br/>Private Subnets · ecs-sg"]
        RDS[("<b>RDS PostgreSQL 16</b><br/>Private Subnets · rds-sg")]
    end

    ECR["<b>ECR</b><br/>Distroless Image"]
    SM["<b>Secrets Manager</b><br/>db-credentials"]
    CW["<b>CloudWatch Logs</b><br/>/ecs/*"]

    Client -->|"IGW"| ALB
    ALB -->|":8080 · /health"| ECS
    ECS -->|":5432 · TLS"| RDS

    ECS -.->|"0.0.0.0/0 · :443"| NAT
    NAT -.-> ECR
    NAT -.-> SM
    NAT -.-> CW

    classDef neutral fill:#18181b,stroke:#3f3f46,stroke-width:1px,color:#f4f4f5
    classDef compute fill:#181a2c,stroke:#6366f1,stroke-width:1.5px,color:#f4f4f5
    classDef data fill:#13201b,stroke:#34d399,stroke-width:1.25px,color:#f4f4f5
    classDef control fill:#111113,stroke:#3f3f46,stroke-width:1px,stroke-dasharray:4 3,color:#e4e4e7

    class Client,ALB,NAT neutral
    class ECS compute
    class RDS data
    class ECR,SM,CW control

    style VPC fill:#0f0f12,stroke:#3f3f46,stroke-width:1px,color:#d4d4d8
    linkStyle default stroke:#71717a,stroke-width:1.5px
```

* **Network isolation:** Only the ALB and NAT Gateway live in public subnets. ECS tasks (`assign_public_ip = false`) and RDS sit in private subnets across 2 AZs.
* **Chained security groups:** Rules reference peer security group IDs (`alb-sg -> ecs-sg -> rds-sg`) instead of CIDR ranges; RDS has no outbound egress rules.
* **IAM separation:** The ECS Task Execution Role can pull from ECR, push CloudWatch logs, and read only the single `db-credentials` secret ARN. The Task Role starts with zero permissions.
* **Secrets & DB transport:** RDS passwords are generated via `random_password`, stored in Secrets Manager, injected into the container as `DB_CREDENTIALS`, and connected over TLS (`sslmode=require`).

## Live AWS Verification

`envs/dev` (40 resources) was deployed live in `ap-south-1` with S3 native state locking (`use_lockfile = true`), tested end-to-end, and destroyed afterward to avoid idle NAT Gateway and RDS billing.

<img width="1920" height="1200" alt="Screenshot from 2026-12-25 19-34-39" src="https://github.com/user-attachments/assets/10209496-af10-4335-aa46-c5c0c6fc90e9" />


Things verified on the live stack:
* `GET /health` returned `200 OK` against RDS PostgreSQL 16 after fixing `app/main.go` to enforce `sslmode=require` (RDS enforces `rds.force_ssl = 1` by default).
* Creating, revealing, and burning pastes worked via the ALB UI and API, with `paste created` and `paste read` JSON logs streaming to `/ecs/ecs-platform-dev`.
* `terraform destroy` removed all 40 resources cleanly (verified zero NAT Gateways, unattached EIPs, ALBs, ECS tasks, or RDS instances left in `ap-south-1`).

## Environments

| Setting | `envs/dev` | `envs/prod` |
|---|---|---|
| **VPC CIDR** | `10.0.0.0/16` | `10.1.0.0/16` |
| **State Key** | `dev/terraform.tfstate` | `prod/terraform.tfstate` |
| **RDS** | `db.t4g.micro` (`multi_az = false`) | `db.t4g.small` (`multi_az = true`) |
| **Secret Recovery** | `0` days | `7` days |
| **Fargate Tasks** | `1` (`256` CPU / `512` MiB) | `2` (`512` CPU / `1024` MiB) |
| **Log Retention** | `7` days | `30` days |

## Layout

```text
.
├── app/                     # Go HTTP API, embedded UI, distroless Dockerfile (~15 MB, non-root)
├── bootstrap/               # S3 remote state bucket (versioned, SSE-S3, public access blocked)
├── modules/
│   ├── vpc/                 # VPC, 2-AZ public/private subnets, IGW, NAT Gateway, route tables, SGs
│   ├── rds/                 # PostgreSQL 16, DB subnet group, Secrets Manager secret
│   ├── iam/                 # ECS Task Execution Role and Task Role
│   └── ecs/                 # ALB, target group, HTTP listener, ECS cluster/task/service, logs
├── envs/{dev,prod}/         # Isolated environment roots
└── .github/workflows/       # Terraform checks, AWS OIDC auth check, Go/Docker build, Trivy scan
```

## App (`app/`)

Single static Go binary (`CGO_ENABLED=0`) in `gcr.io/distroless/static-debian12:nonroot`:
* `GET /` — Embedded HTML UI (`//go:embed`) with a manual reveal step so link previews don't trigger burn-after-reading.
* `GET /health` — Pings PostgreSQL (used by ALB health checks).
* `POST /pastes` — Stores a paste (`{"content":"...","burn_after_read":true}`).
* `GET /pastes/{id}` — Reads inside a `SELECT ... FOR UPDATE` transaction and deletes before commit if burn-after-reading is set.

## Deploy (`envs/dev`)

Requires Terraform `>= 1.11`, AWS CLI (`ap-south-1`), and Docker or Podman.

```bash
# 1. Build and push the image to ECR
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
ECR_URI="${ACCOUNT_ID}[.dkr.ecr.ap-south-1.amazonaws.com/pastebin-api](https://.dkr.ecr.ap-south-1.amazonaws.com/pastebin-api)"

aws ecr create-repository --repository-name pastebin-api --region ap-south-1
aws ecr get-login-password --region ap-south-1 | \
  docker login --username AWS --password-stdin "${ACCOUNT_ID}.dkr.ecr.ap-south-1.amazonaws.com"

docker build --platform linux/amd64 -t "${ECR_URI}:dev" ./app
docker push "${ECR_URI}:dev"

# 2. Create the remote state bucket
cd bootstrap && terraform init && terraform apply

# 3. Deploy dev
cd ../envs/dev
cp terraform.tfvars.example terraform.tfvars
# set container_image in terraform.tfvars to "${ECR_URI}:dev"
terraform init && terraform apply

# 4. Smoke test and tear down
curl -i "http://$(terraform output -raw alb_dns_name)/health"
terraform destroy
```

## CI (`.github/workflows/ci.yaml`)

Runs on pushes and PRs to `main`:
* **Terraform:** `terraform fmt -check -recursive` and `terraform validate` across `bootstrap`, `envs/dev`, and `envs/prod`.
* **AWS OIDC Auth:** Authenticates to AWS STS with job-scoped `id-token: write` and a zero-permission IAM role locked to this repo's immutable GitHub ID (`aws sts get-caller-identity`, no static keys).
* **App:** `go vet`, `go build`, and `docker build`.
* **Security:** Blocking Trivy IaC config scan (`HIGH`/`CRITICAL`, `exit-code: "1"`).

## Known Trade-offs (Dev)

* **HTTP `:80` only:** ACM cannot issue certificates for default `.elb.amazonaws.com` hostnames; production would attach a custom domain, ACM cert on `:443`, and `:80 -> :443` redirect.
* **Single NAT Gateway:** Kept to 1 AZ in dev to limit cost; production would use per-AZ NAT Gateways or VPC Endpoints (`ecr.api`, `ecr.dkr`, `secretsmanager`, `logs`, `s3`).
