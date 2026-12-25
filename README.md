# Cloud bootstrap <!-- {docsify-ignore} -->

This repository holds what is run once in each cloud before any platform can exist there. So far that is AWS,
under `aws/`: CloudFormation stacks that bootstrap the account and seed the [`core` platform](#core-platform).

In order to enable GitHub Actions to create resources in AWS, it's essential to set up AWS Authentication. The preferred method involves configuring an OIDC provider, which leverages OIDC to acquire the short-lived credentials necessary for performing actions.

To establish the OIDC provider, IAM Role, and IAM Policy, CloudFormation stacks have been defined.

## Templates

The following CloudFormation templates are available:

1. `aws/templates/github-oidc.yaml`: This template sets up an OIDC provider, IAM Role and IAM Policy with Required policy set of permissions for GitHub authentication.
   It also holds `idp-cloudformation`, the role CloudFormation uses for the stack `idp` of `platform-portal`
   (`deploy/template.yaml`, `eu-central-1`). It is limited to that template: the stack name, the cluster and service
   name `idp` and the domain `idp.logisticsonline.nl`. Whoever can change that template can give the two roles it
   creates any permission.
2. `aws/templates/secrets.yaml`: This template sets up the [Secrets Manager entries](#secrets) that the platforms read through External Secrets Operator.
3. `aws/templates/ecr.yaml`: the [container registry](#container-registry) and the roles that push to it.

## Usage

Ensure that you review and customize the templates according to your specific requirements before deployment.

To use these templates, follow these steps:

1. Create and configure Cloud Formation stacks with Git Sync([AWS docs](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/git-sync.html)). 
2. Use Following policy to create Cloud Formation Git Sync role.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "cloudformation:CreateChangeSet",
        "cloudformation:DeleteChangeSet",
        "cloudformation:DescribeChangeSet",
        "cloudformation:DescribeStackEvents",
        "cloudformation:ExecuteChangeSet",
        "cloudformation:ListChangeSets",
        "cloudformation:DescribeStacks"
      ],
      "Resource": "arn:aws:cloudformation:*:<account-id>:stack/*/*"
    },
    {
      "Sid": "VisualEditor0",
      "Effect": "Allow",
      "Action": [
        "cloudformation:CreateChangeSet"
      ],
      "Resource": "arn:aws:cloudformation:*:aws:transform/Include"
    },
    {
      "Effect": "Allow",
      "Action": "cloudformation:ValidateTemplate",
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "secretsmanager:CreateSecret",
        "secretsmanager:DescribeSecret",
        "secretsmanager:UpdateSecret",
        "secretsmanager:PutSecretValue",
        "secretsmanager:DeleteSecret",
        "secretsmanager:TagResource",
        "secretsmanager:UntagResource",
        "secretsmanager:GetResourcePolicy"
      ],
      "Resource": [
        "arn:aws:secretsmanager:*:<account-id>:secret:logistics/flux/github-app-*",
        "arn:aws:secretsmanager:*:<account-id>:secret:logistics/core/*",
        "arn:aws:secretsmanager:*:<account-id>:secret:logistics/cloudflare/*",
        "arn:aws:secretsmanager:*:<account-id>:secret:logistics/idp/*"
      ]
    },
    {
      "Effect": "Allow",
      "Action": "secretsmanager:GetRandomPassword",
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "events:PutRule",
        "events:PutTargets",
        "Events:DescribeRule"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "iam:CreateOpenIDConnectProvider",
        "iam:GetOpenIDConnectProvider",
        "iam:DeleteOpenIDConnectProvider",
        "iam:CreateRole",
        "iam:GetRole",
        "iam:DeleteRole",
        "iam:CreatePolicy",
        "iam:GetPolicy",
        "iam:DeletePolicy",
        "iam:DeleteRolePolicy",
        "iam:PutRolePolicy",
        "iam:GetRolePolicy"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": "iam:UpdateAssumeRolePolicy",
      "Resource": "arn:aws:iam::<account-id>:role/GitHubActionsOIDCProviderRole"
    },
    {
      "Action": [
        "kms:ListAliases",
        "kms:TagResource",
        "kms:CreateKey",
        "kms:EnableKeyRotation",
        "kms:DescribeKey",
        "kms:GetKeyPolicy",
        "kms:GetKeyRotationStatus",
        "kms:ListResourceTags",
        "kms:ScheduleKeyDeletion",
        "kms:CreateAlias",
        "kms:DeleteAlias"
      ],
      "Resource": "*",
      "Effect": "Allow"
    },
    {
      "Action": [
        "iam:GetPolicy",
        "iam:GetPolicyVersion",
        "iam:ListPolicyVersions",
        "iam:CreatePolicyVersion",
        "iam:DeletePolicyVersion",
        "iam:DeletePolicy",
        "iam:CreatePolicy",
        "iam:TagPolicy"
      ],
      "Resource": "arn:aws:iam::<account-id>:policy/*",
      "Effect": "Allow"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:CreateRepository",
        "ecr:DescribeRepositories",
        "ecr:TagResource",
        "ecr:GetRepositoryPolicy",
        "ecr:SetRepositoryPolicy",
        "ecr:DeleteRepositoryPolicy",
        "ecr:ListTagsForResource",
        "ecr:PutLifecyclePolicy",
        "ecr:GetLifecyclePolicy",
        "ecr:DeleteLifecyclePolicy",
        "ecr:PutImageScanningConfiguration",
        "ecr:PutImageTagMutability",
        "ecr:UntagResource"
      ],
      "Resource": "arn:aws:ecr:*:<account-id>:repository/logistics/*"
    }
  ]
}
```

## Core platform

`aws/stacks/core.yaml` creates only what Flux and Crossplane cannot create for themselves: the network, the
EKS Auto Mode cluster (version pinned, standard support) and the identities needed to start.
Everything else is declared in `platform-gitops`. The DNS zone of `core` is
`platform.<ROOT_DOMAIN>`. Run it from GitHub Actions, on `main`:
**Core create** and **Core destroy**.

### Before the first run

1. The `github-oidc` and `secrets` stacks are up to date, the latter in the region set by
   `AWS_REGION` in the workflows.
2. The values under [Secrets](#secrets) are filled in. **Core create** stops before creating
   anything if the GitHub App entries or the Cloudflare token are missing.
3. The repository secret `AWS_ROLE_ARN` exists. The other settings are in the `env` block of the two workflows; the ACME email
   is in `platform-gitops`, `platforms/core/flux/platform-settings.yaml`.

`ACME_SERVER` in `core-create.yml` points at the Let's Encrypt staging server. The production server allows 5 identical
certificates a week.

### What create does

Deploys the stack `core`, installs Flux, publishes the `platform-vars` ConfigMap, copies the GitHub
App credentials into the Secret `flux-system/flux-git-auth`, points Flux at
`platform-gitops` (`platforms/core/flux`) and waits until every Kustomization is ready. It prints a
status report, also when it fails. External Secrets Operator later takes the Secret over.

### What destroy does

Refuses while any `Platform` exists, because that would delete the platform's cloud resources; the
workflow prints the commands to delete them. Then it suspends Flux, deletes the Prometheus operator's
resources, removes workloads, load balancers and volumes, deletes the Crossplane composite and managed resources (DNS zone and delegation
included), deletes the stack and checks for leftovers. ECR repositories are kept.

It stops before deleting the stack when something is left behind. Fix the cause and run it again. A
failed leftover check lists what to remove by hand.

### Cluster access

The role that created the stack and the IAM user named in `aws/stacks/core.yaml` are cluster admins.

```bash
aws eks update-kubeconfig --name core-eks --region eu-central-1
```

## Container registry

The `ecr` stack holds one ECR repository per image, so that images can be pushed when `core` does not exist.

| Repository | Pushed from | Keeps |
|---|---|---|
| `logistics/idp` | `platform-portal`, `main` | 5 images |

The stack exports `logistics-ecr-idp-arn`, `logistics-ecr-idp-uri` and `logistics-ecr-idp-push-role-arn`.
Deleting the stack keeps the repository; a new stack then needs a resource import.

To deploy it:

1. The `github-oidc` stack exists, and `platform-portal` is on GitHub.
2. Update the Git Sync role with the `ecr` statement above (`aws/iam/cf-git-sync-role-policy.json`).
3. Check that `IdpRepositoryId` in `aws/stacks/ecr.yaml` matches `gh api repos/LogisticsPet/platform-portal -q .id`
   (a new organisation or repository has other IDs), and merge to `main`.
4. Create a CloudFormation stack with Git Sync, in `eu-central-1`, using that file.

## Secrets

AWS Secrets Manager is the only source of secrets for the platforms. The `secrets` stack creates the
entries; no value is kept in this repository.

### Deploy the stack

1. Add the `secretsmanager` statements above to the Git Sync role (`aws/iam/cf-git-sync-role-policy.json`),
   if it was created without them.
2. Merge to `main`.
3. Create a CloudFormation stack with Git Sync, **in the region of the platforms**, using the stack
   deployment file `aws/stacks/secrets.yaml`.

Then fill in the values in the AWS console: **Secrets Manager** > the secret > **Retrieve secret
value** > **Set secret value** (or **Edit**). Use the **Plaintext** tab, not Key/value, and paste
only the value. Do not pass values on the command line or keep them in files.

| Secret | What to put in it |
|---|---|
| `logistics/flux/github-app-client-id` | Client ID of the GitHub App that Flux uses on `core` and on child platforms |
| `logistics/flux/github-app-private-key` | Private key of that app: the whole `.pem` file, including the `BEGIN` and `END` lines |
| `logistics/core/admin-user-name` | Optional: the IAM user that gets `kubectl` and console access to `core` |
| `logistics/cloudflare/api-token` | Cloudflare API token that can edit DNS in the root domain's zone |
| `logistics/idp/github-oauth` | JSON with the keys `appId`, `clientId`, `clientSecret` and `privateKey` of the portal's GitHub App. The `secrets` stack exports its ARN as `logistics-idp-github-secret-arn` |

The GitHub App has `Contents: Read-only` and is installed only on the `platform-gitops` and
`platform-apis` repositories.

Child platforms use the same app: its key is copied to every child cluster.

### Changing or deleting the stack

- A stack update does not touch values entered by hand, because those resources have no
  `SecretString` or `GenerateSecretString`. Do not add one.
- Do not change `GenerateSecretString` of a generated secret: it generates a new value.
- Deleting the stack keeps the secrets. A new stack then fails because the names are taken; bring the
  existing secrets in with a
  [resource import](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/import-resources.html)
  instead. The same applies after a failed first creation.
