---
name: codex-review
description: Audit one pull request with the Codex CLI in a read-only sandbox and get the findings as JSON. Use when a project tells you to get a Codex audit of a PR, or when the user asks for a Codex review of a PR.
---

# Codex review

This skill runs one Codex audit of one pull request. Codex reads the diff and the code around it. It changes no file. It returns a verdict and a list of findings in a fixed JSON shape.

The project decides when to run it, which audit criteria apply, and what to do when it fails. Codex reads the `AGENTS.md` files of the project, so put the audit criteria there, not in the brief.

## Before you start

- The PR must be on the `origin` remote of the repository. The script fetches `pull/<N>/head`.
- Codex must be installed and logged in. The script checks both and stops with a clear message.
- The audit takes several minutes. Run it in the background and do other work.

## 1. Write the brief

Write a short brief to a file in a scratch folder, not in the repository. Include:

- The intent of the change in two or three sentences.
- The issue or spec that the change must meet, as text. Codex cannot open links that need a login.
- The areas that need the most attention.
- For a re-audit: the findings of the last audit and the fix for each. Tell Codex to check the fixes and to look for new defects.

Do not paste the diff. The script gives Codex the diff range.

## 2. Run the script

```
<skill folder>/scripts/codex-review.sh <repository folder> <PR number> <brief file> <output folder>
```

- `<skill folder>` is the folder of this `SKILL.md`.
- Use an empty output folder outside the repository, for example in a scratch folder.
- The script makes a detached worktree of the PR head in `<output folder>/tree`, and removes it on exit.
- The diff range is from the merge base of the main branch and the PR head. This works for a merged PR too.
- Codex runs with `--ignore-user-config`, so no MCP server, plugin, or hook of the user config runs. The script takes the model from `model` in `~/.codex/config.toml`.
- `CODEX_REVIEW_EFFORT` sets the reasoning effort (default `xhigh`). `CODEX_REVIEW_MODEL` sets the model.

On success the last line gives the verdict, the finding count, and the path of `result.json`.

## 3. Read the result

`result.json` has `verdict`, `summary`, `checked`, and `findings`. Each finding has `id`, `severity`, `file`, `line`, `claim`, `failure_scenario`, `evidence`, and `fix`.

- Each finding is a claim. Before you act on it, read the code at `file` and `line` and confirm the failure scenario. If you can, make it happen with a test or a command.
- The severity from Codex is advisory. Codex often gives a high severity to a failure that only a state the product never makes can cause. Set the real severity yourself and write the reason.
- Drop a finding that you cannot confirm. Report how many findings you dropped and why.
- `checked` tells you what Codex examined. An area that is not in `checked` is not audited.
- The `verdict` follows the Codex severities. Decide the result again from the confirmed findings.

## When it fails

The script exits with a code and a one-line message on standard error.

| Exit code | Meaning | What to do |
|---|---|---|
| 2 | Wrong arguments | Fix the command. |
| 3 | `codex` is not installed | Tell the user the install command in the message. |
| 4 | Codex is not logged in | Tell the user to run `codex login` in a shell. |
| 5 | Git fetch or worktree failed | Read the message. Check the remote and the PR number. |
| 6 | Codex failed | Read `<output folder>/log.txt`. |
| 7 | No result or a wrong shape | Read `<output folder>/log.txt`. |

Do not run Codex in another way to get around a failure. Report the exit code and the message, then follow the project rule for a failed audit.
