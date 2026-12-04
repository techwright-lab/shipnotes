---
layout: default
title: Rails engine
nav_order: 9
permalink: /rails/
---

# Rails engine

The optional Rails engine publishes the released entries as HTML pages, JSON and Atom feeds. It reads the release files in your repository. It needs no database and no migrations. It needs Rails 7.1 or later.

## Install and mount

Put the gem in the default group of your `Gemfile`, so that it loads in production:

```ruby
gem "shipnotes"
```

Mount the engine in `config/routes.rb`:

```ruby
mount Shipnotes::Engine, at: "/changelog"
```

`require "shipnotes"` loads the engine when Rails is already loaded. Bundler does this in a standard Rails app. If you load Shipnotes before Rails, add `require "shipnotes/engine"` after Rails loads.

The release files must be in the deployed app. The engine reads them from the root at runtime.

## Routes

With the engine mounted at `/changelog`, and with the surfaces `app` and `api`:

| Path | Shows |
| --- | --- |
| `/changelog` | Every public entry, newest release first, as HTML. |
| `/changelog/all` | The same page. |
| `/changelog/all.json` | Every public entry as JSON. |
| `/changelog/all.atom` | Every public entry as an Atom feed. |
| `/changelog/app`, `/changelog/api` | One surface, as HTML. |
| `/changelog/app.json`, `/changelog/api.json` | One surface, as JSON. |
| `/changelog/app.atom`, `/changelog/api.atom` | One surface, as an Atom feed. |

A surface page shows the releases that have at least one public entry on that surface. It shows only those entries. An unknown surface returns 404.

The engine's route helpers are `root_path`, `all_releases_path` and `surface_releases_path(key)`. From your app, call them through the engine name, for example `shipnotes.surface_releases_path("api")`.

## Pagination

Each page holds `per_page` releases. The default is 10.

| Query | Effect |
| --- | --- |
| `?page=2` | Shows page 2. The value must be a positive whole number. |
| `?entry=ID` | Shows the page that holds the entry `ID`. A shared link keeps working after newer releases push the entry to a later page. |

A page past the last page, a malformed page number or an unknown entry returns 404. `?entry=` takes precedence over `?page=`.

## Formats

### HTML

The page shows the title and the description. When surfaces are configured, a navigation bar links to every surface and to "All changes". It also links to the Atom feed. Each release shows its version and its date, or only its date when it has no version. Each entry title has a link to that entry, shown on hover. Entries are grouped by `render.group_by`. The fields in `render.details` appear under each title. When more than one detail field is shown, each detail has a label.

Each entry has the anchor `#change-ID`. Each release has the anchor `#release-ID`.

### JSON

The JSON response has this shape:

```json
{
  "title": "Product updates",
  "surface": "app",
  "page": 1,
  "total_pages": 1,
  "releases": [
    {
      "release": "2026.12.01.1",
      "date": "2026-12-01",
      "version": "1.1.0",
      "entries": [
        {
          "id": "export-widgets",
          "title": "Export widgets",
          "kind": "added",
          "audience": "public",
          "flag": "exports",
          "surfaces": ["app"],
          "status": "pending"
        }
      ]
    }
  ]
}
```

| Key | Value |
| --- | --- |
| `title` | The surface title, or `config.title` on the "all" page. |
| `surface` | The surface key, or `null` on the "all" page. |
| `page`, `total_pages` | The current page and the page count. |
| `releases` | The releases on this page: `release`, `date`, `version` (when the release has one) and `entries`. |
| `entries` | Each entry's `id`, every field in the entry file, and `status`. |

`status` is `released` or `pending`. See [Publication rules](#publication-rules). Every field of a public entry is in the JSON, including fields that the HTML page does not show.

### Atom

The feed has one Atom entry for each public change on the page. The entry title is the change title. The content is the detail fields. The link points to the HTML page with `?entry=ID#change-ID`. The published date is the release date. The feed title is the surface title, or `config.title`.

## Configuration

Add an initializer:

```ruby
# config/initializers/shipnotes.rb
Shipnotes.configure do |config|
  config.title = "What's new"
  config.description = "Product updates and fixes."
  config.per_page = 10
  config.layout = "application"
  config.parent_controller = "PublicController"
  config.flag_enabled = ->(flag) { Flipper.enabled?(flag) }
end
```

| Setting | Default | Purpose |
| --- | --- | --- |
| `root` | `nil` | The folder that holds `.shipnotes.yml`. `nil` means `Rails.root`. |
| `config_path` | `nil` | The configuration file, relative to `root`. `nil` means `.shipnotes.yml`. |
| `title` | `"Changelog"` | The heading of the "all" page and the feed. |
| `description` | `nil` | The text under the heading. A surface page uses the surface `description` when it has one. |
| `per_page` | `10` | Releases per page. Values below 1 count as 1. |
| `layout` | `"shipnotes/application"` | The layout. The default is a small standalone page with light and dark colors. |
| `parent_controller` | `"ActionController::Base"` | The class that the engine controller inherits from, as a string. |
| `flag_enabled` | `nil` | A callable that takes a flag name as a string and returns true when the flag is on. |
| `cache` | `nil` | `true` reads the files once per process. `false` reads them on each request. `nil` follows `config.eager_load`. |

The engine reads `parent_controller` when its controller class loads. Set it in an initializer, not later. With your own layout, call your app's route helpers through `main_app`, for example `main_app.root_path`.

## Publication rules

The engine shows only public entries. The [`publication`]({% link configuration.md %}#publication) key in `.shipnotes.yml` decides which entries are public:

- Without `audience_field`, every entry is public.
- With `audience_field`, an entry is public when its value is in `public_values`. The default is `[public]`.
- An entry without a value takes the field's `default`. Without a default, the entry is not public.
- A release without a public entry does not appear.

With `flag_field` and `flag_enabled`, the engine checks the flag of each entry on each request:

- When `flag_enabled` returns false, the status is `pending`. The HTML page shows a "Coming soon" badge next to the title. The JSON has `"status": "pending"`.
- Otherwise the status is `released`. An entry without a flag, or an app without `flag_enabled`, is always `released`.

The Atom feed does not show the status.

## Caching

With caching on, the engine reads `.shipnotes.yml` and the release files once per process. A deploy restarts the process, so new releases appear. To read the files again without a restart, call `Shipnotes::Engine.reset!`.

With the default `cache = nil`, caching follows `config.eager_load`. It is usually on in production and off in development. `flag_enabled` runs on each request in both cases.

## Theme the default views

The default views read CSS variables. Set them in your own stylesheet to match your site, without copying any view:

```css
:root {
  --shipnotes-ink: #eceee8;
  --shipnotes-muted: #a3aaa5;
  --shipnotes-accent: #34d399;
  --shipnotes-accent-ink: #03140c;
  --shipnotes-rule: #242828;
  --shipnotes-font: "Inter", sans-serif;
}
```

| Variable | Default | Used for |
| --- | --- | --- |
| `--shipnotes-ink` | the inherited color | Text and titles |
| `--shipnotes-muted` | `GrayText` | Dates, group headings, details |
| `--shipnotes-accent` | blue: `#1d4ed8` light, `#60a5fa` dark | Links, the current section, the "Coming soon" badge |
| `--shipnotes-accent-ink` | white light, `#0b1220` dark | Text on the current section |
| `--shipnotes-rule` | the text color at 18% | Lines between releases, link borders |
| `--shipnotes-font` | the inherited font | The page font |
| `--shipnotes-width` | `60rem` | The page width |
| `--shipnotes-space` | `clamp(2rem, 6vw, 4.5rem)` | The space above and below the page |
| `--shipnotes-radius`, `--shipnotes-radius-pill` | `0.5rem`, `999px` | Corners |

The styles live in the partial `shipnotes/_styles.html.erb`. The default layout renders it. With your own layout, render it in the `<head>` or write your own CSS for the same class names:

```erb
<%= render "shipnotes/styles" %>
```

## Override the views

Copy the views into your app to edit them. A view at the same path in your app replaces the engine's.

```bash
bin/rails generate shipnotes:views                        # every view and the styles
bin/rails generate shipnotes:views --only entry release   # only these
bin/rails generate shipnotes:views --layout               # the standalone layout too
bin/rails shipnotes:views ONLY=entry,release LAYOUT=1     # the same, as a rake task
```

The generator asks before it replaces a file you already have. Pass `--force`, or `FORCE=1` to the task, to replace without asking.

| Name | Path in your app | Renders |
| --- | --- | --- |
| `index` | `app/views/shipnotes/releases/index.html.erb` | The page: header, releases, pagination |
| `header` | `app/views/shipnotes/releases/_header.html.erb` | The title, the description and the navigation |
| `nav` | `app/views/shipnotes/releases/_nav.html.erb` | The surface links and the feed link |
| `release` | `app/views/shipnotes/releases/_release.html.erb` | One release: version, date and its groups of entries |
| `entry` | `app/views/shipnotes/releases/_entry.html.erb` | One entry: title, badge, link and details |
| `pagination` | `app/views/shipnotes/releases/_pagination.html.erb` | The "Newer" and "Older" links |
| `empty` | `app/views/shipnotes/releases/_empty.html.erb` | The text when nothing is released |
| `atom` | `app/views/shipnotes/releases/index.atom.builder` | The Atom feed |
| `styles` | `app/views/shipnotes/_styles.html.erb` | The CSS of the default views |
| (`--layout`) | `app/views/layouts/shipnotes/application.html.erb` | The standalone layout |

Copy only the partials you change. The views you do not copy keep coming from the engine, so they get fixes when you update the gem.

These instance variables are available in the views:

| Variable | Value |
| --- | --- |
| `@releases` | The releases on this page, newest first. Each has `id`, `date`, `version` and `entries`. |
| `@surface` | The surface, with `key`, `title` and `description`, or `nil` on the "all" page. |
| `@page`, `@total_pages` | The current page and the page count. |

These helpers are available:

| Helper | Returns |
| --- | --- |
| `shipnotes_groups(entries)` | Pairs of `[heading, entries]`, grouped by `render.group_by`. The heading is `nil` without grouping. |
| `shipnotes_details(entry)` | Pairs of `[label, text]` for the `render.details` fields that have text. The label is `nil` when only one detail field is configured. |
| `shipnotes_release_title(release)` | The version, or the id when there is no version. |
| `shipnotes_date(release, format: "%B %-d, %Y")` | The release date, formatted with `strftime`. |
| `shipnotes_entry_url(entry)` | The URL of the page that holds the entry, with its anchor. |
| `shipnotes_page_path(page)` | The path of a page number on the current surface. |
| `shipnotes_feed_url` | The Atom feed URL of the current surface. |
| `shipnotes_publication` | The `Shipnotes::Publication` for this request. Call `status(entry)` on it. |
| `shipnotes_config` | The loaded `.shipnotes.yml`, a `Shipnotes::Config`. |
| `shipnotes_settings` | The engine settings from `Shipnotes.configure`. |

Each entry responds to `id`, `title`, `surfaces` and `[]` for any field, for example `entry["body"]`.

## Build your own page

To show the changelog in your own controller, read the data with `Shipnotes::Publication`:

```ruby
config = Shipnotes::Config.load(Rails.root)
publication = Shipnotes::Publication.new(config, flag_enabled: ->(flag) { Flipper.enabled?(flag) })
releases = publication.releases(surface: "app")
```

`releases` applies the same publication rules as the engine. [Ruby API]({% link ruby-api.md %}#shipnotespublication) lists the methods.
