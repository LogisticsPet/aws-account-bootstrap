#!/usr/bin/env bash
# Creates the core platform: the CloudFormation seed and Flux, pointed at platform-gitops.
# Flux and Crossplane do the rest; no checkout of platform-gitops is needed. Safe to run again.
# Secrets come from AWS Secrets Manager only; see README.md for what to fill in first.
set -euo pipefail

: "${AWS_REGION:?}" "${ROOT_DOMAIN:?}" "${ACME_SERVER:?}"
export AWS_REGION

stage=core
stack=$stage
# core is the management control plane, hence the subdomain.
domain=platform.$ROOT_DOMAIN
dir=$(cd "$(dirname "$0")/.." && pwd)
flux_version=2.10.2

# Another program is also called flux (InfluxData's), so check which one this is.
if [[ $(flux --version 2>/dev/null) != "flux version $flux_version" ]]; then
  echo "The Flux CD CLI $flux_version is required on PATH as 'flux'" >&2
  exit 1
fi

# Holds the GitHub App credentials for as long as the script runs.
umask 077
tmp=$(mktemp -d)
cluster_ready=false

report() {
  echo "--- status"
  kubectl get gitrepositories.source.toolkit.fluxcd.io,kustomizations.kustomize.toolkit.fluxcd.io -n flux-system || true
  kubectl get helmreleases.helm.toolkit.fluxcd.io -A || true
  kubectl get providers.pkg.crossplane.io || true
  kubectl get externalsecrets.external-secrets.io -A || true
  kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded || true
}

on_exit() {
  local status=$?
  rm -rf "$tmp"
  [[ $cluster_ready != true ]] || report
  exit "$status"
}
trap on_exit EXIT

# Fail before creating anything if a secret is missing or obviously wrong. Values are never printed.
read_secret() {
  aws secretsmanager get-secret-value --secret-id "$1" --query SecretString --output text
}

# The command substitution drops the trailing newline that the CLI adds.
client_id=$(read_secret logistics/flux/github-app-client-id)
if [[ ! $client_id =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "logistics/flux/github-app-client-id must hold only the client ID, stored as plaintext" >&2
  exit 1
fi
printf '%s' "$client_id" >"$tmp/client-id"

read_secret logistics/flux/github-app-private-key >"$tmp/private-key"
if [[ $(head -n 1 "$tmp/private-key") != "-----BEGIN "*"PRIVATE KEY-----"* ]]; then
  echo "logistics/flux/github-app-private-key must hold the whole .pem file, stored as plaintext" >&2
  exit 1
fi

# Only External Secrets reads this one, so only check that a value was entered.
has_value=$(aws secretsmanager describe-secret --secret-id logistics/cloudflare/api-token \
  --query "contains(values(VersionIdsToStages || \`{}\`)[], 'AWSCURRENT')" --output text)
if [[ $has_value != True ]]; then
  echo "logistics/cloudflare/api-token has no value" >&2
  exit 1
fi

# Optional: the IAM user that gets kubectl and console access. A secret without a value means nobody.
admin_user=""
has_value=$(aws secretsmanager describe-secret --secret-id logistics/core/admin-user-name \
  --query "contains(values(VersionIdsToStages || \`{}\`)[], 'AWSCURRENT')" --output text)
if [[ $has_value == True ]]; then
  admin_user=$(read_secret logistics/core/admin-user-name)
fi

aws cloudformation deploy \
  --stack-name "$stack" \
  --template-file "$dir/core.yaml" \
  --parameter-overrides "Stage=$stage" "AdminUserName=$admin_user" \
  --capabilities CAPABILITY_IAM \
  --no-fail-on-empty-changeset

output() {
  aws cloudformation describe-stacks --stack-name "$stack" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}

cluster=$(output ClusterName)
aws eks update-kubeconfig --name "$cluster"
cluster_ready=true

flux install --components-extra=image-reflector-controller,image-automation-controller

# Values Flux substitutes into ${VAR} placeholders.
account=$(aws sts get-caller-identity --query Account --output text)
issuer=$(output OidcIssuerUrl)

kubectl create configmap platform-vars -n flux-system \
  --from-literal=ENV_PREFIX="$stage" \
  --from-literal=DOMAIN="$domain" \
  --from-literal=IDP_SECRETS_ROLE_ARN="$(output IdpSecretsRoleArn)" \
  --from-literal=AWS_ACCOUNT_ID="$account" \
  --from-literal=AWS_REGION="$AWS_REGION" \
  --from-literal=CLUSTER_NAME="$cluster" \
  --from-literal=CLUSTER_SECURITY_GROUP_ID="$(output ClusterSecurityGroupId)" \
  --from-literal=EKS_NODE_ROLE_NAME="$(output NodeRoleName)" \
  --from-literal=VPC_ID="$(output VpcId)" \
  --from-literal=OIDC_PROVIDER_ARN="$(output OidcProviderArn)" \
  --from-literal=OIDC_PROVIDER_URL="${issuer#https://}" \
  --from-literal=CERT_ISSUER_NAME="$stage-acme-cert-issuer" \
  --from-literal=ACME_SERVER="$ACME_SERVER" \
  --dry-run=client -o yaml | kubectl apply -f -

# Flux pulls platform-gitops as a GitHub App. External Secrets, installed from that repository,
# takes this Secret over later. Server-side apply keeps no copy of the key in an annotation, and
# --force-conflicts lets a re-run write fields that External Secrets owns by then.
kubectl create secret generic flux-git-auth -n flux-system \
  --from-file=githubAppClientID="$tmp/client-id" \
  --from-file=githubAppPrivateKey="$tmp/private-key" \
  --from-literal=githubAppInstallationOwner=LogisticsPet \
  --dry-run=client -o yaml | kubectl apply --server-side --force-conflicts -f -

# The root of the GitOps tree. platform-gitops declares objects with the same names, so Flux
# manages them from there once it has pulled it. Never prune: that would delete every tier.
kubectl apply -f - <<YAML
apiVersion: source.toolkit.fluxcd.io/v1
kind: GitRepository
metadata:
  name: flux-system
  namespace: flux-system
spec:
  interval: 1m0s
  url: https://github.com/LogisticsPet/platform-gitops
  provider: github
  ref:
    branch: main
  secretRef:
    name: flux-git-auth
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: flux-system
  namespace: flux-system
spec:
  interval: 5m0s
  retryInterval: 1m0s
  path: ./platforms/$stage/flux
  prune: false
  sourceRef:
    kind: GitRepository
    name: flux-system
YAML

kubectl wait kustomization.kustomize.toolkit.fluxcd.io/flux-system \
  -n flux-system --for=condition=Ready --timeout=10m

# The root creates the tiers, and a tier can create further Kustomizations. kubectl only waits
# for the ones that exist when it starts, hence the second pass.
for _ in 1 2; do
  kubectl wait kustomizations.kustomize.toolkit.fluxcd.io --all \
    -n flux-system --for=condition=Ready --timeout=30m
done
