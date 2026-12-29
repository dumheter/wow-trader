# Public repository

WoW Trader is a public repository. Treat every tracked file and commit message as public.

- Never commit secrets, including passwords, tokens, private keys or credentials embedded in URLs.
- Keep personal details and machine-specific settings private. Use repository-relative paths and placeholders in code, documentation and tests. Author names are fine. Use a public or noreply email for commits.
- Keep the actual WoW installation path in the ignored `deploy.toml`. Leave `addons_dir` blank in `deploy.example.toml`. Deployment output can include local paths, so redact it before sharing.
- Use synthetic test data. Keep real SavedVariables, logs and local captures out of Git. Check screenshots and recordings for account names, chat and other identifying details before sharing them.
- Before committing, review `git status --short` and `git diff --cached`. Never force-add private files. If you find a secret in history, stop before pushing and alert the maintainer without repeating the value.
