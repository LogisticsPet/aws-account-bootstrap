#!/usr/bin/env bash
# Destroys the core platform. Everything created outside the CloudFormation stack
# (load balancers, volumes, Crossplane resources) is removed first. Stops rather than deleting
# the stack if something is left, and checks for leftovers afterwards. Safe to run again.
set -euo pipefail

: "${AWS_REGION:?}" "${ROOT_DOMAIN:?}"
export AWS_REGION

stage=core
stack=$stage
cluster=$stage-eks
# core is the management control plane, hence the subdomain.
domain=platform.$ROOT_DOMAIN

# Retries until the command succeeds and prints nothing (or 0).
wait_until_empty() {
  local out
  for _ in {1..60}; do
    out=$("$@") && [[ -z $out || $out == 0 ]] && return 0
    sleep 10
  done
  echo "Timed out waiting for: $*" >&2
  return 1
}

has_crd() {
  [[ -n $(kubectl get crd "$1" --ignore-not-found -o name) ]]
}

# Platforms are whole child platforms. Deleting managed resources below would
# destroy their networks and clusters, so they have to be deleted first.
refuse_if_platforms_exist() {
  local crd platforms
  # Not has_crd: a failing kubectl must stop the script, not skip the check.
  crd=$(kubectl get crd platforms.platform.logisticsonline.nl --ignore-not-found -o name)
  [[ -n $crd ]] || return 0
  platforms=$(kubectl get platforms.platform.logisticsonline.nl --all-namespaces \
    -o jsonpath='{range .items[*]}  {.metadata.namespace}/{.metadata.name}{"\n"}{end}')
  [[ -z $platforms ]] && return 0

  cat >&2 <<EOM
Refusing to destroy $cluster: it is the control plane of these platforms:
$platforms
Destroying it would delete their cloud resources. Nothing has been changed.
For each platform, remove its file from fleet/ in platform-gitops, merge, then run:
  kubectl annotate platform <name> -n <namespace> platform.logisticsonline.nl/allow-delete=true
  kubectl delete platform <name> -n <namespace> --cascade=foreground
Run this script again when "kubectl get platforms -A" shows none.
EOM
  return 1
}

suspend_flux() {
  has_crd kustomizations.kustomize.toolkit.fluxcd.io || return 0
  local name
  # The root first, then twice over the rest: a Kustomization that is still running can
  # resume the ones it manages.
  {
    kubectl get kustomizations.kustomize.toolkit.fluxcd.io flux-system -n flux-system --ignore-not-found -o name
    for _ in 1 2; do
      kubectl get kustomizations.kustomize.toolkit.fluxcd.io -n flux-system -o name
    done
  } | while read -r name; do
    kubectl patch "$name" -n flux-system --type=merge -p '{"spec":{"suspend":true}}'
  done
}

# The Prometheus operator adds finalizers that only it can remove. Uninstalling its Helm release
# removes it first and then waits on those resources forever, so delete them while it still runs.
delete_prometheus_resources() {
  local kind
  for kind in prometheuses prometheusagents alertmanagers thanosrulers; do
    has_crd "$kind.monitoring.coreos.com" || continue
    kubectl delete "$kind.monitoring.coreos.com" --all --all-namespaces --timeout=5m
  done
}

# A composite resource re-creates what it composes, so it goes before the managed resources.
# Only the top level ones: deleting them in the foreground removes what they compose, in order.
delete_composites() {
  local types type found namespace name
  types=$(kubectl api-resources --categories=composite -o name)
  for type in $types; do
    found=$(kubectl get "$type" --all-namespaces -o json |
      jq -r '.items[] | select(.metadata.ownerReferences == null) | "\(.metadata.namespace // "-") \(.metadata.name)"')
    [[ -n $found ]] || continue
    while read -r namespace name; do
      # platform-apis refuses to delete its resources without this annotation.
      kubectl annotate "$type" "$name" -n "$namespace" --overwrite platform.logisticsonline.nl/allow-delete=true
      kubectl delete "$type" "$name" -n "$namespace" --cascade=foreground --timeout=15m
    done <<<"$found"
  done
}

cleanup_cluster() {
  aws eks update-kubeconfig --name "$cluster"
  kubectl get namespaces >/dev/null # fail here if the API server is unreachable
  refuse_if_platforms_exist

  echo "--- suspending Flux so nothing is re-created"
  suspend_flux

  echo "--- deleting Prometheus operator resources"
  delete_prometheus_resources

  # External Secrets stays too: managed resources may need the Secrets it owns to be
  # deleted, and uninstalling it removes its CRDs and with them those Secrets.
  echo "--- uninstalling Helm releases (Crossplane stays until its resources are gone)"
  if has_crd helmreleases.helm.toolkit.fluxcd.io; then
    kubectl get helmreleases.helm.toolkit.fluxcd.io -A -o json |
      jq -r '.items[] | select(.metadata.name != "crossplane" and .metadata.name != "external-secrets") | "\(.metadata.namespace) \(.metadata.name)"' |
      while read -r namespace name; do
        kubectl delete helmreleases.helm.toolkit.fluxcd.io "$name" -n "$namespace" --timeout=10m
      done
  fi

  echo "--- removing remaining workloads, load balancers and volumes"
  local namespace
  for namespace in $(kubectl get namespaces -o json |
    jq -r '.items[].metadata.name | select(test("^(kube-.*|flux-system|crossplane-system|external-secrets)$") | not)'); do
    kubectl delete deployments,statefulsets,ingresses,persistentvolumeclaims --all -n "$namespace" --timeout=10m
  done
  kubectl get services -A -o json |
    jq -r '.items[] | select(.spec.type == "LoadBalancer") | "\(.metadata.namespace) \(.metadata.name)"' |
    while read -r namespace name; do
      kubectl delete service "$name" -n "$namespace" --timeout=10m
    done
  wait_until_empty kubectl get persistentvolumes -o name

  local vpc
  vpc=$(aws eks describe-cluster --name "$cluster" --query cluster.resourcesVpcConfig.vpcId --output text)
  wait_until_empty aws elbv2 describe-load-balancers \
    --query "length(LoadBalancers[?VpcId=='$vpc'])" --output text

  echo "--- deleting Crossplane composite resources"
  delete_composites

  echo "--- deleting Crossplane managed resources"
  if [[ -n $(kubectl api-resources --categories=managed -o name) ]]; then
    kubectl delete managed --all --all-namespaces --timeout=15m
    wait_until_empty kubectl get managed --all-namespaces -o name
  fi

  echo "--- removing nodes"
  kubectl delete nodepools.karpenter.sh --all --timeout=10m ||
    echo "Node pools not fully removed, continuing"
}

left=0
leftover() { # <what> <ids>
  [[ -n $2 && $2 != None ]] || return 0
  echo "LEFTOVER $1: $2" >&2
  left=1
}

# Read only. Reports what costs money or would get in the way of the next create.
# ECR repositories are kept on purpose.
check_leftovers() {
  local found arn arns parent

  arns=$(aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerArn' --output text)
  for arn in $arns; do
    [[ $arn != None ]] || continue
    found=$(aws elbv2 describe-tags --resource-arns "$arn" --output text \
      --query "TagDescriptions[?Tags[?Key=='eks:eks-cluster-name' && Value=='$cluster']].ResourceArn")
    leftover "load balancer" "$found"
  done

  # Auto Mode instances and their volumes are hidden without --include-managed-resources.
  found=$(aws ec2 describe-instances --include-managed-resources --query 'Reservations[].Instances[].InstanceId' --output text \
    --filters "Name=tag:eks:eks-cluster-name,Values=$cluster" \
    Name=instance-state-name,Values=pending,running,stopping,stopped)
  leftover "instance" "$found"

  found=$(aws ec2 describe-volumes --include-managed-resources --query 'Volumes[].VolumeId' --output text \
    --filters "Name=tag:eks:eks-cluster-name,Values=$cluster")
  leftover "volume" "$found"

  found=$(aws ec2 describe-nat-gateways --query 'NatGateways[].NatGatewayId' --output text \
    --filter "Name=tag:Name,Values=$stage-nat" Name=state,Values=pending,available)
  leftover "NAT gateway" "$found"

  found=$(aws ec2 describe-addresses --query 'Addresses[].AllocationId' --output text \
    --filters "Name=tag:Name,Values=$stage-nat")
  leftover "elastic IP" "$found"

  found=$(aws route53 list-hosted-zones-by-name --dns-name "$domain." \
    --query "HostedZones[?Name=='$domain.'].Id" --output text)
  leftover "Route53 zone" "$found"

  # Ask the parent zone's own name server, so that no cache can answer.
  parent=$(dig +short NS "$ROOT_DOMAIN" | head -n 1)
  if [[ -z $parent ]]; then
    leftover "unchecked delegation" "no name server found for $ROOT_DOMAIN"
  else
    found=$(dig +norecurse +noall +answer +authority NS "$domain" "@$parent")
    found=$(awk '$4 == "NS" && $1 == name {print $5}' name="$domain." <<<"$found" | tr '\n' ' ')
    leftover "NS delegation of $domain in Cloudflare" "$found"
  fi

  if ((left)); then
    echo "Remove the leftovers listed above by hand" >&2
    return 1
  fi
  echo "No leftovers found"
}

if ! err=$(aws cloudformation describe-stacks --stack-name "$stack" 2>&1 >/dev/null); then
  if [[ $err == *"does not exist"* ]]; then
    echo "Stack $stack does not exist, nothing to destroy"
    check_leftovers
    exit 0
  fi
  echo "$err" >&2
  exit 1
fi

if err=$(aws eks describe-cluster --name "$cluster" 2>&1 >/dev/null); then
  cleanup_cluster
elif [[ $err != *ResourceNotFoundException* ]]; then
  echo "$err" >&2
  exit 1
fi

echo "--- deleting stack $stack"
aws cloudformation delete-stack --stack-name "$stack"
aws cloudformation wait stack-delete-complete --stack-name "$stack"

echo "--- checking for leftovers"
check_leftovers
