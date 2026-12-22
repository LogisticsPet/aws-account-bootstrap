# Cloud Formation stacks for account bootstrapping <!-- {docsify-ignore} -->

In order to enable GitHub Actions to create resources in AWS, it's essential to set up AWS Authentication. The preferred method involves configuring an OIDC provider, which leverages OIDC to acquire the short-lived credentials necessary for performing actions.

To establish the OIDC provider, IAM Role, and IAM Policy, CloudFormation stacks have been defined.

## Templates

The following CloudFormation templates are available:

1. `templates/terraform-state.yaml`: This template sets up a S3 Bucket and DynamoDB table for terraform state storing and locking.
2. `templates/github.yaml`: This template sets up an OIDC provider, IAM Role and IAM Policy with Required policy set of permissions for GitHub authentication.
3. `templates/ecr-registry.yaml`: This template sets up a private ECR registry for storing Docker images and Helm charts.
4. `templates/secrets.yaml`: This template sets up the [Secrets Manager entries](#secrets) that the platforms read through External Secrets Operator.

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
        "arn:aws:secretsmanager:*:<account-id>:secret:logistics/children/*",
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
        "dynamodb:CreateTable",
        "dynamodb:DescribeTable",
        "dynamodb:DescribeContinuousBackups",
        "dynamodb:DescribeTimeToLive",
        "dynamodb:ListTagsOfResource",
        "dynamodb:DeleteTable",
        "dynamodb:TagResource",
        "dynamodb:UpdateContinuousBackups",
        "dynamodb:UpdateTimeToLive"
      ],
      "Resource": "arn:aws:dynamodb:*:<account-id>:table/*",
      "Effect": "Allow"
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
        "s3:CreateBucket",
        "s3:PutBucketPolicy",
        "s3:ListBucket",
        "s3:GetBucketPolicy",
        "s3:GetBucketAcl",
        "s3:GetBucketCors",
        "s3:GetBucketWebsite",
        "s3:GetBucketVersioning",
        "s3:GetAccelerateConfiguration",
        "s3:GetBucketRequestPayment",
        "s3:GetBucketLogging",
        "s3:GetLifecycleConfiguration",
        "s3:GetReplicationConfiguration",
        "s3:GetEncryptionConfiguration",
        "s3:GetBucketObjectLockConfiguration",
        "s3:GetBucketTagging",
        "s3:GetBucketPublicAccessBlock",
        "s3:PutEncryptionConfiguration",
        "s3:PutBucketVersioning",
        "s3:DeleteBucketPolicy",
        "s3:PutLifecycleConfiguration",
        "s3:PutBucketPublicAccessBlock",
        "s3:DeleteBucket",
        "s3:PutBucketTagging",
        "s3:PutBucketAcl",
        "s3:PutBucketOwnershipControls",
        "s3:GetBucketOwnershipControls"
      ],
      "Resource": "arn:aws:s3:::*",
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
        "ecr:DeleteRepository",
        "ecr:DescribeRepositories",
        "ecr:TagResource",
        "ecr:GetRepositoryPolicy",
        "ecr:SetRepositoryPolicy",
        "ecr:DeleteRepositoryPolicy",
        "ecr:ListTagsForResource",
        "ecr:PutLifecyclePolicy"
      ],
      "Resource": "arn:aws:ecr:*:<account-id>:repository/*"
    }
  ]
}
```

## Secrets

AWS Secrets Manager is the only source of secrets for the platforms. The `secrets` stack creates the
entries; no value is kept in this repository.

### Deploy the stack

1. Add the `secretsmanager` statements above to the Git Sync role (`iam/cf-git-sync-role-policy.json`),
   if it was created without them.
2. Merge to `main` and wait for CI to commit `generated/secrets.yaml`.
3. Create a CloudFormation stack with Git Sync, **in the region of the platforms**, using the stack
   deployment file `stacks/secrets.yaml`.

Then fill in the values in the AWS console: **Secrets Manager** > the secret > **Retrieve secret
value** > **Set secret value** (or **Edit**). Use the **Plaintext** tab, not Key/value, and paste
only the value. Do not pass values on the command line or keep them in files.

| Secret | What to put in it |
|---|---|
| `logistics/flux/github-app-client-id` | Client ID of the GitHub App that Flux on `core` uses |
| `logistics/flux/github-app-private-key` | Private key of that app: the whole `.pem` file, including the `BEGIN` and `END` lines |
| `logistics/children/ssh-private-key` | Private SSH key that child platforms pull Git with. Not the control plane's key |
| `logistics/children/ssh-known-hosts` | `known_hosts` lines for `github.com` |
| `logistics/cloudflare/api-token` | Cloudflare API token that can edit DNS in the root domain's zone |
| `logistics/idp/github-oauth` | JSON with the keys `clientId`, `clientSecret` (GitHub OAuth app) and `token` (GitHub personal access token) |
| `logistics/idp/rds-password` | Nothing: generated |
| `logistics/idp/session-secret` | Nothing: generated |

The GitHub App has `Contents: Read-only` and is installed only on the GitOps and `platform-apis`
repositories. The old `logistics/flux/ssh-*` secrets are not part of the stack and are no longer used by
`core`.

### Changing or deleting the stack

- A stack update does not touch values entered by hand, because those resources have no
  `SecretString` or `GenerateSecretString`. Do not add one.
- Do not change `GenerateSecretString` of a generated secret: it generates a new value.
- Deleting the stack keeps the secrets. A new stack then fails because the names are taken; bring the
  existing secrets in with a
  [resource import](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/import-resources.html)
  instead. The same applies after a failed first creation.
