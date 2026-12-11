# Identity and secret recovery

Use this when: an operation reports an author-identity, secret, clean-filter, or
hook blocker. Ordinary Git operations do not load it.

## Identity

Use the user's verified GitHub noreply alias when attribution/privacy requires
it. Accept an existing `@users.noreply.github.com` address; never construct the
account-specific alias. The commit/push runner calls `check-author-email.sh`.
Use `--staged`, `--range`, or `--all` only for focused diagnosis. Fix future
identity with scoped `git config`; existing-history repair needs authorization.

## Secret response

The commit runner owns staged added-lines scanning and uses `gitleaks` when
available. A finding blocks until removed, made fixture-safe, or allowlisted by
exact fingerprint after confirming it is not real.

If a real secret entered remote/shared history: rotate or revoke first, establish
affected refs/consumers, choose additive removal or a coordinated authorized
rewrite, then verify refs and notify collaborators when SHAs changed. Deleting a
working-tree value does not unpublish it.

For a requested full audit, prefer `gitleaks detect --redact -v`. Otherwise
source `scripts/secret-patterns.sh` and scan tracked files, relevant config, and
`git log --all -p`. Networked credential verification is deliberate, not routine.

## Local companions

Personal notes live in gitignored local companions next to their shared
versions: `<NAME>.local.md` (`TODO.local.md`, `STATUS.local.md`, …) and
`.octopus.local/` next to `.octopus/`. Definition and canonical ignore lines:
make-a-change `docs/open-project-format.md` §3.5 (`*.local.*`, `.octopus.local/`).

- `staged-local-companion` (blocker): unstage with `git restore --staged <path>`;
  never commit it, even on request, without the user confirming the content is
  shareable — then it belongs in the shared file, not the companion.
- `tracked-local-companion:N` (warning): already in history. Report it; untrack
  (`git rm --cached`) or rewrite only with the user's authorization.
- `gitignore-missing-local-pattern` (warning): offer to append `*.local.*` and
  `.octopus.local/`.

The pre-commit hook blocks a newly added companion and warns on a tracked one.

## Clean filters and hooks

For intentionally secret-bearing versioned files, use a repository-owned clean
filter plus `.gitattributes`, set it required, re-stage, and verify the index blob.
Prefer generated config or a secret manager unless this is established policy.

When explicitly asked for commit protection, run `scripts/install-hooks.sh
<repo>` as a preview. Apply only the approved copy/symlink method and never
overwrite an existing hook.
