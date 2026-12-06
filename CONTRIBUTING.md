# Contributing to devlab

Thanks for helping! devlab has two kinds of contributions:

## 1. Labs (no Java needed)
A lab is a folder under `labs/<module>/<id>/` with `lab.yaml`, `README.md`, `setup.sh`,
`check.sh`, hints and a `solution/solve.sh`. The full contract is in
[project.md, Section 6](project.md#6-lab-format-the-contract-between-content-and-engine).

Rules:
- All content is original. Do not copy text from courses, books or websites.
- Scripts start with `#!/usr/bin/env bash`, use LF line endings and pass `shellcheck`.
- `check.sh` checks outcomes, not the exact commands used.
- `setup.sh` is idempotent.
- `devlab lint labs/` must pass (available from milestone M1).

A detailed lab-writing guide will be added together with the first labs (milestone M3).

## 2. Code
- JDK 25, Maven (use `./mvnw`). Run `./mvnw verify` before opening a PR. It runs tests and the
  formatting check; `./mvnw spotless:apply` fixes formatting.
- One feature per PR, with tests. Explain any new dependency in one line in the PR description.
- Read [project.md](project.md) first, especially Section 9.4 (security) and Section 16 (rules).

## License
By contributing you agree that code is licensed under MIT and lab content under CC BY 4.0.
