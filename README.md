# Shipnotes

Shipnotes keeps your changelog as one small YAML file per change, the same way changesets, changie and towncrier do. It adds three things those tools leave to you:

- **A pull request check that knows what needs an entry.** You map paths to *surfaces* (your app, your API, your MCP tools). The check reads the diff and fails when a change to a surface has no entry for that surface.
- **Versions that only move through a release.** `shipnotes release` computes the next semantic version from the entries and writes it to your version files. The check rejects a version edited by hand, and it re-verifies a release pull request against what `release` would have written.
- **Breaking-change detection for contracts.** When an OpenAPI document or an MCP tool catalog changes in a breaking way, the check requires an entry that bumps the major version.

It also renders `CHANGELOG.md`, prints release notes for GitHub releases, and ships an optional Rails engine that publishes the changelog as HTML, JSON and Atom.

The core uses only the Ruby standard library. It does not need Rails, a database or `bundle install` to run in CI.

**Documentation:** https://techwright-lab.github.io/shipnotes/ ([changelog](https://techwright-lab.github.io/shipnotes/changelog/))

## Install

```ruby
# Gemfile
gem "shipnotes", group: :development
```

Use the default group instead if you mount the Rails engine. Requires Ruby 3.2 or later.

```bash
bundle install
bundle exec shipnotes init            # or: shipnotes init --rails, shipnotes init --version-file lib/my_gem/version.rb
```

`init` writes `.shipnotes.yml`, `changelog/unreleased/` and `changelog/releases/`.

## Everyday use

```bash
shipnotes new                                   # asks for each field on a terminal
shipnotes new --title "Search your sites" --kind added --body "A search box on every page."
shipnotes status                                # unreleased entries, their bump, the next version
shipnotes lint                                  # validate every entry and release file
shipnotes check origin/main                     # what CI runs
```

An entry is one file in `changelog/unreleased/`. Its file name is its id.

```yaml
# changelog/unreleased/search-your-sites.yml
title: Search your sites
kind: added
body: A search box on every page.
```

## Releasing

```bash
shipnotes release --dry-run      # show the version, the files it writes and the entries it moves
shipnotes release                # write changelog/releases/<id>.yml, bump version files, render CHANGELOG.md
shipnotes release --version 2.0.0-rc.1   # choose the version yourself (pre-releases included)
shipnotes notes 1.4.0            # Markdown for one release, for `gh release create --notes-file`
shipnotes current                # the current version
shipnotes next                   # the version the unreleased entries lead to
```

`release` moves every unreleased entry into one release file and deletes the entry files. Open the result as its own pull request. The check verifies it:

- it adds exactly one release file;
- the release holds exactly the entries it deletes;
- the version is the one the entries require (or a valid `--version` choice);
- every version file agrees;
- it changes nothing else.

The first release may keep the version that is already in your version file (`shipnotes release --version 0.1.0`). After that, each release must be newer than the last.

## Configuration

Everything lives in `.shipnotes.yml`. Every key is optional. This example shows the whole surface area:

```yaml
directory: changelog               # entries in changelog/unreleased, releases in changelog/releases

# The entry schema. Types: string, text, enum, list, date, boolean.
fields:
  title: { type: string, required: true, description: One line that names the change }
  kind: { type: enum, required: true, values: [added, improved, fixed, deprecated, removed, security] }
  compatibility: { type: enum, required: true, values: [additive, compatible_fix, breaking, none] }
  audience: { type: enum, values: [public, internal], default: public }
  what: { type: text }
  action: { type: string }
  sunset: { type: date }
  flag: { type: string }

# Conditional requirements. `when` matches when a field has one of the values.
rules:
  - when: { kind: deprecated }
    require: [sunset]
  - when: { compatibility: breaking }
    require: [action]
    reject: { action: [none] }
    message: a breaking change needs a real action for integrators   # optional

# Path globs that make a change need an entry. Entries then carry a required
# `surfaces` list. A glob ending in /** matches everything below it.
surfaces:
  app:
    title: Product updates
    paths: [app/views/**, app/javascript/**, config/routes.rb]
    exclude: [app/views/admin/**]
  api:
    title: API changes
    contract: { file: openapi.json, differ: openapi }       # breaking changes need a major entry
  mcp:
    contract: { file: contract/mcp_tools.json, differ: mcp_tools }

# Regexes on changed lines that need an entry, for example a new feature flag.
triggers:
  - name: feature flag
    pattern: 'Flipper\.enabled\?\('
    paths: [app, config]
    surface: app                     # optional; without it any entry satisfies the trigger

check:
  require_entry: auto                # auto (surfaces if any, else always), always, surfaces
  ignore: [test/**, "**/*.md"]       # with `always`: changes only here need no entry ("*.md" is the root only)

versioning:
  scheme: semver                     # or none
  release_id: version                # version (1.4.0.yml) or date (2026.12.01.1.yml, for apps)
  initial: 0.0.0                     # the starting version when there is no release and no version file
  bump:
    field: compatibility             # which field decides the bump
    levels: { breaking: major, additive: minor, compatible_fix: patch }
    surfaces: [api, mcp]             # optional: only entries on these surfaces bump the version
  files:                             # written by `release`, checked by `check`
    - { path: lib/my_gem/version.rb, pattern: 'VERSION = "(?<version>[^"]+)"' }
    - { path: package.json, json: version }
    - { path: openapi.json, json: info.version }

render:
  output: CHANGELOG.md               # null to skip writing a file
  template: config/changelog.md.erb  # optional ERB template
  title: Changelog
  group_by: kind                     # headings follow the enum's order
  headings: { improved: Changed }    # rename a heading
  details: [what, action]            # fields shown under each entry title

publication:
  audience_field: audience           # only these values are published
  public_values: [public]
  flag_field: flag                   # entries behind an off flag show as "coming soon" in the engine

require: [lib/shipnotes/differs.rb]  # Ruby files that define custom differs
```

The default configuration is Keep a Changelog: `title`, `kind` (added, changed, deprecated, removed, fixed, security) and `body`. `removed` bumps major, `added`, `changed` and `deprecated` bump minor, `fixed` and `security` bump patch.

Every entry may also set `bump: major | minor | patch | none` to override the computed bump.

## CI

GitHub Actions:

```yaml
changelog:
  if: github.event_name == 'pull_request'
  runs-on: ubuntu-latest
  permissions: { contents: read, pull-requests: read }
  steps:
    - uses: actions/checkout@v5
      with: { fetch-depth: 0 }
    - uses: ruby/setup-ruby@v1
      with: { bundler-cache: true }
    - env:
        GH_TOKEN: ${{ github.token }}
        PR_NUMBER: ${{ github.event.pull_request.number }}
        OASDIFF: /usr/local/bin/oasdiff      # only for an openapi contract
      run: bundle exec shipnotes check "origin/${{ github.base_ref }}" --skip-label no-changelog
```

- `--skip-label no-changelog` reads the pull request's labels with the GitHub CLI. With the label set, the entry rule is skipped. The schema, version and breaking-change checks still run.
- `--skip-entry` does the same without a label, for local runs.
- The `openapi` differ runs [oasdiff](https://github.com/oasdiff/oasdiff). Pass `--oasdiff PATH`, set `OASDIFF`, or put it on `PATH`. Without it the REST diff is skipped with a note.

## Custom differs

A differ is any object with `call(base_text, head_text, options)` that returns `Shipnotes::Finding` values. Raise `Shipnotes::Differs::Skipped` when it cannot run.

```ruby
# lib/shipnotes/differs.rb, listed under `require:`
class GraphqlDiffer
  def self.call(base, head, _options)
    removed = types(base) - types(head)
    removed.map { |name| Shipnotes::Finding.new(subject: name, breaking: true, internal: false, message: "type removed") }
  end

  def self.types(schema) = schema.scan(/^type (\w+)/).flatten
end
```

```yaml
surfaces:
  graphql:
    contract: { file: schema.graphql, differ: GraphqlDiffer }
```

## Rails engine

```ruby
# config/routes.rb
mount Shipnotes::Engine, at: "/changelog"
```

| Path | Shows |
|---|---|
| `/changelog` | every public entry, newest release first |
| `/changelog/<surface>` | one surface |
| `/changelog/all.json`, `/changelog/<surface>.json` | JSON with entry status |
| `/changelog/all.atom`, `/changelog/<surface>.atom` | Atom feed |
| `?page=2`, `?entry=<id>` | a page, or the page that holds an entry |

```ruby
# config/initializers/shipnotes.rb
Shipnotes.configure do |config|
  config.title = "What's new"
  config.description = "Product updates and fixes."
  config.per_page = 10
  config.layout = "application"                        # default: a small standalone layout
  config.parent_controller = "PublicController"        # default: ActionController::Base
  config.flag_enabled = ->(flag) { Flipper.enabled?(flag) }
  config.root = Rails.root                             # where .shipnotes.yml lives
  config.cache = nil                                   # nil: cache when the app eager-loads
end
```

Restyle the default views with CSS variables (`--shipnotes-accent`, `--shipnotes-ink` and others), or copy them into your app to edit them:

```bash
bin/rails generate shipnotes:views --only entry release   # or: bin/rails shipnotes:views ONLY=entry,release
```

A view at the same path in your app replaces the engine's. The helpers `shipnotes_groups`, `shipnotes_details`, `shipnotes_date`, `shipnotes_entry_url` and `shipnotes_publication` are available there.

To build your own page instead, read the data directly:

```ruby
config = Shipnotes::Config.load(Rails.root)
Shipnotes::Publication.new(config, flag_enabled: ->(flag) { Flipper.enabled?(flag) }).releases(surface: "app")
```

## Compared with other tools

| | Shipnotes | changesets | changie | towncrier |
|---|---|---|---|---|
| One file per change | yes | yes | yes | yes |
| Custom fields and rules | yes | no | yes | no (custom types only) |
| Bump computed from entries | yes | yes (the highest bump the files declare) | yes | no |
| Check knows which paths need an entry | yes | per package | no | no |
| Release PR verified in CI | yes | no | no | no |
| OpenAPI / MCP breaking-change gate | yes | no | no | no |
| Rails engine with HTML, JSON, Atom | yes | no | no | no |
| Monorepo packages | no | yes | yes | no |

## Development

```bash
bundle install
bundle exec rake test
bundle exec rubocop
```

Shipnotes uses itself. A pull request that changes `lib/`, `app/`, `config/` or `exe/` needs an entry in `changelog/unreleased/`.

## License

MIT. See `LICENSE.txt`.
