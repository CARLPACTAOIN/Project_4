# GitHub access

Specify the repository with commands such as `gh issue list --repo CARLPACTAOIN/Project_4` or `gh api repos/CARLPACTAOIN/Project_4`. This workspace can lack a local Git checkout.

If sandboxed `gh` returns HTTP 401 or reports an invalid token, run `gh api user --jq .login` via `exec_command` with `sandbox_permissions: "require_escalated"` before asking the user to sign in again. In this Windows workspace, the escalated call can use the existing `CARLPACTAOIN` sign-in from the Windows keyring. If it succeeds, run the authorized GitHub operations with escalation as needed.
