# Changelog

## [0.2.0] - 2026-12-05

### Added

- Copy the Rails engine's views into your app with `rails generate shipnotes:views`

  The HTML page is now split into partials (header, nav, release, entry, pagination, empty) that you can copy one at a time, with `--only` and `--layout`, or with the `shipnotes:views` rake task. The default views read `--shipnotes-*` CSS variables, so a site can restyle them without copying any view. New helper: `shipnotes_date`.

### Changed

- The pull request that adopts Shipnotes may backfill past releases

  When the base has no `.shipnotes.yml` and no changelog folder, `shipnotes check` notes that the pull request adopts Shipnotes and skips the release-file rules, so it can add several backfilled release files at once. The schema still validates them.

## [0.1.0] - 2026-12-01

### Added

- First release: changelog entries as files, a CI check, computed versions, contract diffs and a Rails engine

  Extracted from a production Rails app. Commands: init, new, status, lint, check, release, render, notes, current, next. Includes OpenAPI (oasdiff) and MCP tool-catalog breaking-change checks and a mountable engine with HTML, JSON and Atom.

