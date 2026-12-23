---
name: validate-bootstrap
description: Offline validation of the CloudFormation templates and shell scripts in core-bootstrap. Use after editing templates, iam policies or scripts.
---

From the repository root:

```bash
cfn-lint templates/secrets.yaml generated/*.yaml
for f in iam/*.json; do python3 -m json.tool "$f" >/dev/null || echo "BAD $f"; done
find . -name '*.sh' -exec bash -n {} \;
cfn-lint core.yaml
command -v shellcheck >/dev/null && shellcheck --severity=warning scripts/*.sh
for f in .github/workflows/*; do ruby -ryaml -e 'YAML.load_file(ARGV[0])' "$f" || echo "BAD $f"; done
```

`templates/` that use `!Rain::Include` cannot be linted directly. To render one as CI does, run
`transform.py` into a temporary copy of the repository (it rewrites files in its output folder) and
then `rain package`. Never deploy.
