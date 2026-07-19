---
name: sample-flow
description: Sample flow skill for golden tests — references spec dir and base branch. Use when validating the generator.
argument-hint: "[feature-name]"
groups:
  - sample
---

# Sample Flow

Run %%invoke%% with %%args%% to start the flow.

## Steps

1. Read specs in `{{spec_dir}}`.
2. Branch off `{{base_branch}}`.
