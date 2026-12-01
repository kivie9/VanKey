# VanKey documentation

| Folder | For | Contents |
|---|---|---|
| [guide/](guide/) | End users (in Vietnamese) | [Quick guide](guide/user-guide.md), [forgotten password](guide/forgot-password.md) ([English](guide/forgot-password.en.md)), [printable recovery sheet](guide/recovery-sheet.md) |
| [technical/](technical/) | Developers and reviewers | [Vault file format](technical/vault-format.md), [per-item sync](technical/sync.md), [threat model](technical/threat-model.md), [core API](technical/core-api.md), [design system](technical/design-system.md), [design decisions](technical/decisions.md) |
| [operations/](operations/) | The person who publishes and runs VanKey | [Operations notes](operations/operations-notes.md), [Google Drive setup](operations/google-drive-setup.md) |
| [project/](project/) | Current state | [Status](project/STATUS.md), [Changelog](project/CHANGELOG.md) |
| [testing/](testing/) | AI agents asked to test VanKey (in Vietnamese) | [Test plan](testing/ai-test-plan.md) |

Also here:
- [SECURITY.md](SECURITY.md): how to report a vulnerability.
- `brand/` and `branding/`: logo and icon files.

## Where to start

- **I want to use VanKey:** [guide/user-guide.md](guide/user-guide.md).
- **I want to know how the data is protected:** [technical/vault-format.md](technical/vault-format.md), [technical/sync.md](technical/sync.md), then [technical/threat-model.md](technical/threat-model.md).
- **I want to build or change the code:** the [README in the repo root](../README.md), then [technical/core-api.md](technical/core-api.md).
- **I want to publish a release:** [operations/operations-notes.md](operations/operations-notes.md).
- **I want to know what works and what is not verified:** [project/STATUS.md](project/STATUS.md).
