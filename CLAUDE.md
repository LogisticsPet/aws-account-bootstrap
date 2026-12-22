# core-bootstrap

CloudFormation for the AWS account, and (after ADR-0002) the seed of the `core` cluster.
These notes override the parent `LogisticsPet/CLAUDE.md`, which still describes CDKTF.

Plan: `../../documentation/docs/infrastructure/adr-implementation-plan.md`. Branch: `feature/adr-implementation`.

## Layout
- `templates/` sources; `generated/` is built by CI with `rain package`, do not edit by hand
- `stacks/` CloudFormation Git sync deployment files: a merge to `main` deploys
- `iam/*.json` deploy role policies, included into `templates/github-oidc.yaml`; `transformation/transform.py` wraps `${...}` in `Fn::Sub` in CI

## Rules
- No secret values in templates, scripts, output or files. Never add `SecretString` to an entry, never change `GenerateSecretString`. Secrets are `Retain`.
- The user enters secret values in the AWS console.
- Seed only what Flux and Crossplane cannot create. Crossplane never manages a stack resource.
- `logistics/platforms/*` is not readable by `core`.
- Do not run `create.sh`, `destroy.sh` or `aws cloudformation deploy` unless asked.

## Check
`/validate-bootstrap`; review with the `core-cfn-reviewer` agent.
