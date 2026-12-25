# cloud-bootstrap

What is run once in each cloud before any platform can exist there. AWS only so far, under `aws/`:
CloudFormation for the account, and the seed of the `core` cluster (ADR-0002). This repository is public.
For this repository these notes override the parent `LogisticsPet/CLAUDE.md`.

Plan: `../../documentation/docs/infrastructure/adr-implementation-plan.md`. Phases 1 and 2 are implemented; nothing has run live.

## Layout
- `aws/stacks/core.yaml` seed stack of `core` (network, EKS Auto Mode, bootstrap IAM, console access); deployed by **Core create**
- `.github/workflows/core-create.yml`, `core-destroy.yml` **Core create** / **Core destroy**; each stage is a step, with no script files
- Non-sensitive settings of `core` (region, root domain, ACME server) are in the workflows' `env`; region and domain are in both
- `aws/templates/` are deployed as written; there is no render step
- `aws/templates/ecr.yaml` central container registry: what must exist without `core`, with one push role per source repository
- `aws/stacks/` the other files here are Git sync deployment files: a merge to `main` deploys them; `core.yaml` is not synced
- Deploy role policies are inline in `aws/templates/github-oidc.yaml`, limited to what `aws/stacks/core.yaml` and the workflows need
- `aws/iam/cf-git-sync-role-policy.json` policy of the Git sync role, applied by hand

## Rules
- No secret values in templates, workflows, output or files. Never add `SecretString` to an entry, never change `GenerateSecretString`. Secrets are `Retain`.
- The user enters secret values in the AWS console.
- Seed only what Flux and Crossplane cannot create. Crossplane never manages a stack resource.
- `logistics/platforms/*` is not readable by `core`.
- No account IDs or secrets in the repository or in Actions logs.
- `platform-gitops` declares `GitRepository` and `Kustomization` `flux-system` with the same spec as `core-create.yml`; change both together. So are the `platform-vars` names its manifests use.
- Do not run **Core create**, **Core destroy** or `aws cloudformation deploy` unless asked.

## Check
`/validate-bootstrap`; review with the `core-cfn-reviewer` agent.
