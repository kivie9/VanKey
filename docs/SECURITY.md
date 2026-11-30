# Security Policy

VanKey stores passwords, keys and 2FA codes. If you find a security vulnerability, report it privately. It should not be made public before a fix is available.

## How to report

1. **Recommended:** use GitHub's private vulnerability reporting: go to the repo page and choose **Security → Report a vulnerability**.
2. Or email: vankey@onigix.com.

Include: steps to reproduce, the app or server version, and the impact you observed. Testing must not access data or accounts that do not belong to the tester.

## Scope

- The VanKey app (`app/`), the server (`server/`), and the formats (`docs/technical/vault-format.md`, `docs/technical/sync.md`).
- No independent audit has been done yet. Known gaps are listed in [project/STATUS.md](project/STATUS.md).

## Response time

`3 working days`. Fixed vulnerabilities are recorded in [CHANGELOG.md](project/CHANGELOG.md).
