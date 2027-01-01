---
id: getting-started
title: Getting started
sidebar_label: Getting started
sidebar_position: 2
---

# Getting started

Qbit AI Toolkit is currently developed as a source repository. The repository owns the asset catalog, reusable installers, validation contracts, and the documentation source.

## Repository layout

```text
qbit-ai-toolkit/
├── catalog.json
├── schemas/
├── installers/
│   └── codex-ai-tooling/
├── agent-assets/
├── prompts/
├── libraries/
├── templates/
├── docs/
├── tests/
└── tools/
```

`docs/` holds the canonical English documentation, Persian translations in `docs/i18n/fa/`, and documentation images in `docs/assets/`.

## Documentation development

The [Qbit Developer Docs Portal repository](https://github.com/qbit-hub/qbit-docs-portal) builds the approved Toolkit guides. Run the following in a Portal checkout with its Toolkit source revision set to the revision under review:

```bash
bun install --frozen-lockfile
bun run build
bun run serve
```

The Portal serves Persian under `/ai-toolkit/` and English under `/en/ai-toolkit/`.

## Repository validation

Repository metadata and static contracts are validated with:

```bash
python tools/validate.py
```

Platform-specific wrappers and layered tests are available under `tools/` and `tests/`. A successful unit test run does not replace repository validation: catalog, manifest, templates, version pins, and hygiene rules must also agree.

## Documentation-first changes

For behavior or architecture changes:

1. Define the intended contract and compatibility behavior in documentation.
2. Update schemas or catalog metadata when the machine-readable contract changes.
3. Implement the behavior without creating a second source of truth.
4. Add meaningful unit, integration, and E2E coverage where applicable.
5. Validate documentation, implementation, and release metadata together.

Installer compatibility namespaces such as `.qbit-toolkit/` and existing managed-block markers are historical on-disk contracts. The repository rename to `qbit-ai-toolkit` does not implicitly rename those paths; changing them requires an explicit migration design.
