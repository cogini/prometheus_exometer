# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

`prometheus_exometer` is a library (no OTP application/supervisor of its own) that reads metrics registered in [Exometer](https://github.com/Feuerlabs/exometer_core) and renders them in Prometheus text exposition format. It is a mix of Elixir (`lib/`) and Erlang (`src/`, compiled automatically by Mix).

Toolchain versions are pinned in `.tool-versions` (asdf/mise). CI (`.github/workflows/test.yml`) runs a matrix of Elixir 1.15–1.20 × OTP 25–29, so avoid language/stdlib features newer than Elixir 1.15.

## Commands

```sh
mix deps.get                          # also: mix setup
mix compile --warnings-as-errors      # CI compiles with this flag
mix test                              # run all tests
mix test test/format_test.exs         # single file
mix test test/format_test.exs:20      # single test by line
mix format                            # uses Styler plugin (see .formatter.exs)
mix credo
mix dialyzer
mix quality                           # local: test, format check, credo, unused deps, deps.audit, dialyzer
mix quality.ci                        # what CI runs after tests (adds hex.audit, strict credo)
mix coveralls.html                    # coverage
```

Formatting is done by `mix format` with the Styler plugin, which rewrites code (alias ordering, pipe chains, etc.), not just whitespace — run it before committing.

## Architecture

### Labels are encoded in Exometer names

Exometer has no notion of labels, so a labeled metric is stored as a separate Exometer entry whose name is the parent name plus atoms of the form `:'key="value"'`. `PrometheusExometer.Metrics.combine_name_labels/2` does this encoding (via `String.to_atom`, hence the README warning to never derive labels from external input). All `Metrics` update helpers (`inc`, `dec`, `set`, `observe`, `observe_duration`, `tc`, …) go through `update/2,3`, which calls `:exometer.update_or_create/2` so metrics are lazily created from the `exometer_core` `defaults` config.

### Custom Exometer probes (`src/*.erl`)

`prometheus_exometer_counter`, `_gauge`, `_histogram`, `_summary` implement the `exometer_probe` behaviour and back the `:prometheus_counter` / `:prometheus_gauge` / `:prometheus_histogram` types that users register in `exometer_core` config. On `probe_init` each probe:

- creates an internal entry `Name ++ [:internal]` (and for histograms, per-bucket counters `Name ++ [:bucket, B]` plus `sum`/`count`) tagged `prometheus: %{internal: true, parent: Name}`;
- calls `exometer_admin:set_default(Name ++ ['_'], ...)` so that any labeled child `Name ++ [label_atom]` auto-creates with `prometheus: %{parent: Name, sub: true}`.

The `prometheus` options map in an entry's Exometer options (`description`, `type`, `unit`, `export_unit`, `suffix`, `buckets`, `export_buckets`, `export_quantiles`, `parent`, `internal`, `sub`) is how all Prometheus-specific metadata travels from config to output.

### Scrape / output path

1. `PrometheusExometer.scrape/1` (`lib/prometheus_exometer.ex`) lists all enabled Exometer entries and groups them into parents with children, using the `parent` key in the prometheus options. Entries marked `internal` are dropped (except for prometheus_* typed children).
2. `PrometheusExometer.FormatText.format_entry/2` emits `# HELP`/`# TYPE` headers for each parent and data lines for the parent and its children. `format_data/5` dispatches on Exometer type (`:prometheus_histogram`, `:histogram` → summary with quantiles, `:counter`, `:gauge`, `:meter`, `:spiral`, …).
3. `PrometheusExometer.Convert` handles naming: `split_name_labels/2` strips the parent prefix off a child's name to recover label atoms, `convert_name` prepends `config.namespace` and appends `suffix`, and optionally applies user "converter" modules (any module exporting `prometheus_convert_name/2`, returning `{new_name, labels}` or anything else to fall through). `convert_unit` handles `unit`→`export_unit` (e.g. `:us`→`:seconds`).
4. Output is an iolist; scrape also appends a scrape-duration metric and, when `namespace` is set, a `<namespace>_up` metric.

`FormatText` and `Convert` are `@moduledoc false` internals; their functions are public only so tests can call them.

`PrometheusExometer.SampleMetrics` is an optional GenServer that periodically calls `{m, f, a}` functions and writes results to gauges.

### Config

`config/dev.exs` and `config/test.exs` contain a full example `exometer_core` `defaults`/`predefined` setup mapping the custom types to the probe modules; tests depend on it. Test env also configures `junit_formatter` (reports in `_build/test/junit-reports`, consumed by CI).
