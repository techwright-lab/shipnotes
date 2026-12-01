---
layout: default
title: Shipnotes
nav_order: 1
permalink: /
---

# Shipnotes

Shipnotes keeps your changelog as one small YAML file per change. Changesets, changie and towncrier use the same model. Shipnotes adds three things that those tools leave to you:

- **A pull request check that knows which changes need an entry.** You map paths to *surfaces*, for example your app and your API. The check reads the diff. It fails when a change to a surface has no entry for that surface.
- **Versions that move only through a release.** `shipnotes release` computes the next semantic version from the entries and writes it to your version files. The check rejects a version that someone edits by hand. It also verifies a release pull request against what `release` would write.
- **A breaking-change gate for contracts.** When an OpenAPI document or an MCP tool catalog changes in a breaking way, the check requires an entry that bumps the major version.

Shipnotes also renders `CHANGELOG.md` and prints release notes for GitHub releases. An optional Rails engine publishes the changelog as HTML, JSON and Atom.

[Get started]({% link getting-started.md %}){: .btn .btn-primary }
[Browse the source](https://github.com/techwright-lab/shipnotes){: .btn }

## Requirements

| Requirement | Supported |
| --- | --- |
| Ruby | 3.2 or later |
| Runtime dependencies | None. The core uses only the Ruby standard library. |
| Rails | 7.1 or later, only for the [Rails engine]({% link rails.md %}) |
| Git | Required for `shipnotes check` |

The core does not need Rails, a database or `bundle install` to run in CI. Released versions are on [RubyGems](https://rubygems.org/gems/shipnotes).

## Pages

- [Getting started]({% link getting-started.md %}): install, write the first entry, add the CI job and make the first release.
- [Writing entries]({% link entries.md %}): entry files, `shipnotes new`, the default schema and validation errors.
- [Configuration]({% link configuration.md %}): every key in `.shipnotes.yml`, with defaults and errors.
- [Pull request check]({% link check.md %}): what `shipnotes check` verifies, in order, and how to run it in CI.
- [Releasing]({% link releasing.md %}): `release`, the release pull request, `notes`, `current` and `next`.
- [Versioning]({% link versioning.md %}): how the bump is computed, pre-releases and version files.
- [Contracts and differs]({% link contracts.md %}): the OpenAPI and MCP differs, and how to write your own.
- [Rails engine]({% link rails.md %}): mount the changelog as HTML, JSON and Atom pages.
- [Command reference]({% link cli.md %}): every command, option and exit code.
- [Ruby API]({% link ruby-api.md %}): the classes a project can call from Ruby.
- [Compared with other tools]({% link comparison.md %}): when to choose Shipnotes and when to choose another tool.
- [Contributing]({% link contributing.md %}): tests, lint, releases and the docs site.

The [changelog]({% link changelog.md %}) lists the changes in each Shipnotes release.

Shipnotes is distributed under the [MIT License](https://github.com/techwright-lab/shipnotes/blob/main/LICENSE.txt).
