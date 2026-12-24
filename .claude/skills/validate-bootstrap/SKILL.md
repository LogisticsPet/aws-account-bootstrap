---
name: validate-bootstrap
description: Offline validation of the CloudFormation templates and workflows in cloud-bootstrap. Use after editing templates, IAM policies or workflows.
---

From the repository root:

```bash
cfn-lint aws/stacks/core.yaml aws/templates/*.yaml
python3 -m json.tool aws/iam/cf-git-sync-role-policy.json >/dev/null
# Also runs shellcheck on every run step. Needs Docker.
docker run --rm -v "$PWD:/repo:ro" -w /repo rhysd/actionlint:1.7.12
```

Never deploy.
