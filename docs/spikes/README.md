# Spikes

A **spike** is a timeboxed, throwaway experiment that answers one question a decision depends on. Its code is evidence, never a starting point: v1 starts from a clean project.

## Rules

- **One question per spike**, tied to a named decision in the project's decision record.
- **Set the timebox up front** (1 day by default). When it runs out, stop and record what you know, whatever the state.
- **Layout:** code goes in `spikes/NNN-slug/`, and the write-up in `docs/spikes/NNN-slug.md`, with the same number and slug.
- **Define the result before running.** The "How results change the plan" table is filled in *before* the run. The verdict then picks one of its rows.
- **The spike is done when** the Results table is complete, the verdict names a row, and the Index below is updated.

## Template

```markdown
# NNN: Title

| | |
|---|---|
| Status | planned / running / done |
| Timebox | |
| Dates | started …, finished … |
| Code | `spikes/NNN-slug/` |
| Feeds | the decision record → section |

## Question

## How results change the plan

| Result | Meaning |
|---|---|

## Procedure

## Results

## Verdict

## Notes
```

## Index

| # | Spike | Status | Verdict |
|---|---|---|---|
| 001 | [iCloud upload observability](001-icloud-upload-observability.md) | done | Upload byte progress works sandboxed and unsandboxed: v1 ETA on `Progress`, App Store is a v2 candidate |
| 002 | [iCloud download observability](002-icloud-download-observability.md) | done | Ceiling: download state, per-file and system-wide bytes, and queued files are all visible. The TN3150 opt-out holds. |
