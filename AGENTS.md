# AGENTS.md — votium-infrastructure

AWS infrastructure for Votium (Hyperledger Fabric based), deployed via Terraform 1.9.8 on us-east-2 with two environments: `development` and `production`.

## Commands (run from repo root)

All commands go through `make` targets that wrap `scripts/*.sh`:

| Command | Action |
|---------|--------|
| `make init` | `terraform init` with backend config (reads `BACKEND_CONFIG` env) |
| `make plan` | `terraform plan -var-file="environment/${ENV}/terraform.tfvars" -out="${ENV}-plan.tfplan"` |
| `make apply` | `terraform apply <plan-file>` — fails if no plan file exists |
| `make destroy` | `terraform destroy -var-file="..."` — prompts for env name confirmation |
| `make validate` | `terraform validate` + `terraform fmt -check -recursive` |
| `make lint` | `terraform fmt -check -recursive` |
| `make bootstrap` | Creates S3 bucket + DynamoDB table for remote state backend |
| `make cleanup` | Deletes S3 bucket + DynamoDB table (only after destroy) |
| `make kubeconfig` | Updates kubeconfig for the `votium-${ENV}-eks` cluster |
| `make argo-bootstrap` | Bootstraps Argo CD app-of-apps (`kubectl apply -k kubernetes/argocd/bootstrap`) |
| `make argo-sync` | Syncs Argo CD Applications (argocd, base, backend, database) |
| `make argo-status` | Shows status of Argo CD Applications |
| `make k8s-status` | Read-only kubectl status queries (namespaces, policies, workloads) |
| `make k8s-db-secret` | Creates the `database-postgres-credentials` Secret in ns `database` |

Set `ENV=production` to target production (defaults to `development`).

The Makefile loads `.env` (gitignored, see `.env.example` for shape). Required vars: `AWS_PROFILE`, `AWS_REGION`, `ENV`, `TF_STATE_BUCKET`, `TF_LOCK_TABLE`, `BACKEND_CONFIG`.

## Terraform layout

- `terraform/main.tf` — root module wiring (networking + security-groups + ecr)
- `terraform/environment/<env>/terraform.tfvars` — per-env variable files
- `terraform/modules/` — reusable modules. **Currently in use**: `networking`, `security-groups`, `ecr`, `eks`, `github-actions-iam`. Other dirs listed in `structure.md` (load-balancer, waf, monitoring, logging, tags) are planned but **not yet implemented**. The EKS cluster, ECR repos, and GitHub Actions OIDC IAM are deployed.
- State backend: S3 (`votium-terraform-state-dev`) + DynamoDB locking (`votium-terraform-locks-dev`), configured in `backend.tf` and overridable at init via `BACKEND_CONFIG`.

Scripts always use `terraform -chdir=terraform` (they do not `cd`). CI runs `terraform init -backend=false` (no real backend needed for validation).

## Version constraints

- Terraform `>= 1.9.0, < 2.0.0` (`.terraform-version` pins 1.9.8)
- AWS provider `~> 5.0`

## CI

GitHub Actions workflow (`.github/workflows/flow.yaml`): triggers on PRs and pushes to `main` that touch `terraform/`, `templates/`, or `kubernetes/`. Runs Terraform `fmt -check -recursive` → `init -backend=false` → `validate`, plus Kustomize builds of the backend/database overlays and the Argo CD manifests.

## Important gotchas

- `plans/` is gitignored — contains planning documents, not code.
- `.tfvars` files are gitignored (except examples); actual values live in `terraform/environment/<env>/terraform.tfvars`.
- `kubeconfig.sh` is a placeholder (empty file).
- `docs/architecture.md` is empty — no architecture doc exists yet.
- ECR repos use `IMMUTABLE` tags, `AES256` encryption, and scan-on-push.
- VPC flow logs and SSH CIDRs are configurable per environment (prod enables flow logs with 90-day retention; dev does not).
- Kubernetes resources are GitOps-managed by **Argo CD** (app-of-apps in `kubernetes/argocd/`). Backend and PostgreSQL use Kustomize `base` + `overlays/<env>`; cross-cutting manifests (namespaces/policies/quotas/limit-ranges/rbac) are applied as `Directory` by the `votium-base` Application. The deprecated `k8s-apply`/`k8s-delete` targets should not be used on Argo-managed resources.
- Egress to Internet (GitHub) from private subnets requires a **NAT Gateway**, enabled via `enable_nat_gateway` per environment.
