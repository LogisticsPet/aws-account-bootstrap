# core-bootstrap

CloudFormation for the AWS account, and the seed of the `core` cluster (ADR-0002). This repository is public.
For this repository these notes override the parent `LogisticsPet/CLAUDE.md`.

Plan: `../../documentation/docs/infrastructure/adr-implementation-plan.md`. Phases 1 and 2 are implemented; nothing has run live.

## Layout
- `core.yaml` seed stack of `core` (network, EKS Auto Mode, bootstrap IAM, console access); deployed by `scripts/create.sh`
- `scripts/create.sh`, `scripts/destroy.sh` run by the **Core create** / **Core destroy** workflows
- `config.env` non-sensitive settings of `core` (region, root domain, ACME server)
- `templates/` sources; `generated/` is built by CI with `rain package`, do not edit by hand
- `stacks/` CloudFormation Git sync deployment files: a merge to `main` deploys
- `iam/*.json` deploy role policies, included into `templates/github-oidc.yaml`; `transformation/transform.py` wraps `${...}` in `Fn::Sub` in CI

## Rules
- No secret values in templates, scripts, output or files. Never add `SecretString` to an entry, never change `GenerateSecretString`. Secrets are `Retain`.
- The user enters secret values in the AWS console.
- Seed only what Flux and Crossplane cannot create. Crossplane never manages a stack resource.
- `logistics/platforms/*` is not readable by `core`.
- No account IDs or secrets in the repository or in Actions logs.
- `platform-gitops` declares `GitRepository` and `Kustomization` `flux-system` with the same spec as `create.sh`; change both together. So are the `platform-vars` names its manifests use.
- Do not run `scripts/create.sh`, `scripts/destroy.sh` or `aws cloudformation deploy` unless asked.

## Check
`/validate-bootstrap`; review with the `core-cfn-reviewer` agent.
