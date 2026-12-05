---
layout: default
title: Compared with other tools
nav_order: 13
permalink: /comparison/
---

# Compared with other tools

Shipnotes, changesets, changie and towncrier all keep one file per change and build a changelog from those files. They differ in what they check and in what they compute.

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

## changesets

[changesets](https://github.com/changesets/changesets) is a JavaScript tool for npm packages. Each change is a Markdown file that names the packages it touches and their bump type. It bumps the versions in `package.json`, writes a changelog for each package and publishes to npm. It is designed for monorepos with many packages that depend on each other. `changeset status --since=main` fails when a changed package has no changeset, so its check knows packages, though not arbitrary paths.

## changie

[changie](https://github.com/miniscruff/changie) is a single Go binary that works with any language. Each change is a YAML file with a kind and typed custom fields, which each kind can require or skip. It can compute the next version from the kinds and merge the files into a changelog. It supports several projects in one repository.

## towncrier

[towncrier](https://github.com/twisted/towncrier) is a Python tool. Each change is a small "news fragment" file whose name holds the issue number and the type. Types are configurable, but a fragment has no other fields. It does not compute a version: you pass it, or it reads it from a Python package. `towncrier check` fails a branch that adds no fragment. It does not map paths to parts of the project.

## When to choose another tool

Shipnotes manages one version for one repository. Choose changesets or changie when one repository publishes several packages with their own versions.

Choose changesets when your project is a set of npm packages and you want the release pull request that its GitHub action opens.

Choose changie or towncrier when the project is not Ruby and you do not need a path-aware check or a contract gate. Shipnotes runs on any repository, but it needs Ruby 3.2 or later in CI.
