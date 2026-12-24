---
name: validate-bootstrap
description: Offline validation of the CloudFormation templates and workflows in core-bootstrap. Use after editing templates, iam policies or workflows.
---

From the repository root:

```bash
cfn-lint templates/secrets.yaml generated/*.yaml
for f in iam/*.json; do python3 -m json.tool "$f" >/dev/null || echo "BAD $f"; done
cfn-lint core.yaml
# Also runs shellcheck on every run step. Needs Docker.
docker run --rm -v "$PWD:/repo:ro" -w /repo rhysd/actionlint:1.7.12
```

`templates/` that use `!Rain::Include` cannot be linted directly. To render one as CI does, run
`transform.py` into a temporary copy of the repository (it rewrites files in its output folder) and
then `rain package`. Never deploy.
