# OTLP backend comparison

How do observability projects and vendors convert OTLP data, and can signals still be correlated across them, ideally by the exact same attribute name?

## Layout

- `HISTORY.md`: goal, decisions, findings so far and next steps. Start here.
- `SUMMARY.md`: default mapping and conflict rules for every project, with main findings.
- `COMPARISON.md`: one example input and how each vendor stores it, one table per vendor.
- `<Brand>/`: cloned source code, one folder per brand (not committed).
- `<Brand>/otel-collector/`: symlinks to that brand's components in the OpenTelemetry Collector repo. They only resolve after cloning.
- `repos.txt`: the projects and the exact commits the findings refer to.
- `deployment/`: Docker Compose files (to come).

## Setup

```bash
scripts/clone-repos.sh            # pinned commits, matches the findings
scripts/clone-repos.sh --latest   # default branches instead
```

These are full clones and take several GB.

## Plan

1. Read the source and fill in the comparison table.
2. Design the bench.
3. Add the Docker Compose files so anyone can reproduce the results.
