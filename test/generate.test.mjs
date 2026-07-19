// Golden-file + fail-loud tests for the generator engine and Claude/Cursor adapters.
// Run with: node --test ai-feature-builder/test/generate.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { generate, parseCanonical, substitute } from '../generate.mjs';

const SAMPLE_SKILL = readFileSync(
  new URL('./fixtures/canonical-sample.md', import.meta.url),
  'utf8',
);

// A canonical rule, kept inline so the only shipped fixture file is the required skill sample.
const SAMPLE_RULE = `---
name: sample-layer
description: Sample layer rule for golden tests — applies under the backend source root.
path-globs:
  - "{{backend_src}}/**"
---

# Sample Layer Rules

Keep it clean under \`{{backend_src}}\`.
`;

const CONFIG = {
  prefix: 'ai-fb-',
  agents: ['claude', 'cursor'],
  paths: { backend_src: 'src/backend', frontend_src: 'src/frontend', spec_dir: 'docs/implementation' },
  git: { base_branch: 'main' },
  api: { prefix: '/api' },
  trello: { board: 'Development', prefix: 'TASK' },
};

const norm = (s) => s.replace(/\s+$/, '');
const find = (arts, prefix) => arts.find((a) => a.path.startsWith(prefix));

test('Claude skill emission: frontmatter shape + resolved placeholders + slash/$ARGUMENTS wording', () => {
  const art = find(generate(SAMPLE_SKILL, CONFIG, 'skill'), '.claude/skills/');
  assert.equal(art.path, '.claude/skills/ai-fb-sample-flow/SKILL.md');

  const expected = `---
name: ai-fb-sample-flow
description: Sample flow skill for golden tests — references spec dir and base branch. Use when validating the generator.
argument-hint: "[feature-name]"
---

# Sample Flow

Run /ai-fb-sample-flow with $ARGUMENTS to start the flow.

## Steps

1. Read specs in \`docs/implementation\`.
2. Branch off \`main\`.`;
  assert.equal(norm(art.contents), norm(expected));
});

test('Cursor skill emission: name+description only + "use skill"/AskQuestion wording', () => {
  const art = find(generate(SAMPLE_SKILL, CONFIG, 'skill'), '.cursor/skills/');
  assert.equal(art.path, '.cursor/skills/ai-fb-sample-flow/SKILL.md');

  const expected = `---
name: ai-fb-sample-flow
description: Sample flow skill for golden tests — references spec dir and base branch. Use when validating the generator.
---

# Sample Flow

Run the \`ai-fb-sample-flow\` skill with the arguments you provide to start the flow.

## Steps

1. Read specs in \`docs/implementation\`.
2. Branch off \`main\`.`;
  assert.equal(norm(art.contents), norm(expected));
});

test('Cursor rule emission: globs + alwaysApply:false frontmatter', () => {
  const art = find(generate(SAMPLE_RULE, CONFIG, 'rule'), '.cursor/rules/');
  assert.equal(art.path, '.cursor/rules/sample-layer.mdc');

  const expected = `---
description: Sample layer rule for golden tests — applies under the backend source root.
globs: src/backend/**
alwaysApply: false
---

# Sample Layer Rules

Keep it clean under \`src/backend\`.`;
  assert.equal(norm(art.contents), norm(expected));
});

test('Claude rule emission: paths: frontmatter', () => {
  const art = find(generate(SAMPLE_RULE, CONFIG, 'rule'), '.claude/rules/');
  assert.equal(art.path, '.claude/rules/sample-layer.md');

  const expected = `---
paths:
  - "src/backend/**"
---

# Sample Layer Rules

Keep it clean under \`src/backend\`.`;
  assert.equal(norm(art.contents), norm(expected));
});

test('Unknown placeholder throws (no partial output)', () => {
  const bad = `---
name: broken
description: has an unknown placeholder
---

Body references {{does_not_exist}}.
`;
  assert.throws(() => generate(bad, CONFIG, 'skill'), /Unknown placeholder/);
});

test('Missing config key throws (no partial output)', () => {
  const incomplete = { ...CONFIG, git: {} }; // base_branch missing
  assert.throws(() => generate(SAMPLE_SKILL, incomplete, 'skill'), /Missing config key/);
});

test('substitute rejects placeholders with inner spaces', () => {
  assert.throws(() => substitute('value {{ prefix }}', CONFIG), /inner spaces/);
});

test('parseCanonical splits frontmatter (scalars + block list) from body', () => {
  const { frontmatter, body } = parseCanonical(SAMPLE_SKILL);
  assert.equal(frontmatter.name, 'sample-flow');
  assert.equal(frontmatter['argument-hint'], '[feature-name]');
  assert.deepEqual(frontmatter.groups, ['sample']);
  assert.match(body, /^# Sample Flow/);
});

// --- Pack sources: the same unchanged generator must emit correct output for a pattern-specific
//     pack read from examples/clean-architecture/. ---

const PACK_SKILL = readFileSync(
  new URL('../examples/clean-architecture/skills/add-endpoint/skill.md', import.meta.url),
  'utf8',
);
const PACK_RULE = readFileSync(
  new URL('../examples/clean-architecture/rules/domain-layer/rule.md', import.meta.url),
  'utf8',
);

test('Pack skill (clean-architecture/add-endpoint): read from examples/ + resolved Claude/Cursor output', () => {
  const arts = generate(PACK_SKILL, CONFIG, 'skill');
  const { frontmatter: fm } = parseCanonical(PACK_SKILL);

  const claudeArt = find(arts, '.claude/skills/');
  assert.equal(claudeArt.path, '.claude/skills/ai-fb-add-endpoint/SKILL.md');
  assert.ok(
    claudeArt.contents.startsWith(
      `---\nname: ai-fb-add-endpoint\ndescription: ${fm.description}\nargument-hint: "${fm['argument-hint']}"\n---\n`,
    ),
    'Claude skill frontmatter mismatch',
  );

  const cursorArt = find(arts, '.cursor/skills/');
  assert.equal(cursorArt.path, '.cursor/skills/ai-fb-add-endpoint/SKILL.md');
  assert.ok(
    cursorArt.contents.startsWith(`---\nname: ai-fb-add-endpoint\ndescription: ${fm.description}\n---\n`),
    'Cursor skill frontmatter mismatch',
  );
  assert.ok(!/^argument-hint:/m.test(cursorArt.contents), 'Cursor skill must not carry argument-hint');

  // Every {{placeholder}} in the pack source resolves through the unchanged generator.
  for (const a of arts) assert.ok(!/\{\{[^}]*\}\}/.test(a.contents), `residual placeholder in ${a.path}`);
  assert.match(claudeArt.contents, /POST \/api\/agents\/\{id\}\/run/); // {{api_prefix}} resolved
  assert.match(claudeArt.contents, /src\/backend\/core\/domain/); // {{backend_src}} resolved
});

test('Pack rule (clean-architecture/domain-layer): read from examples/ + translated Claude/Cursor frontmatter', () => {
  const arts = generate(PACK_RULE, CONFIG, 'rule');
  const { frontmatter: fm, body } = parseCanonical(PACK_RULE);
  const resolvedBody = substitute(body, CONFIG); // this rule's body carries no placeholders

  const claudeArt = find(arts, '.claude/rules/');
  assert.equal(claudeArt.path, '.claude/rules/domain-layer.md');
  assert.equal(
    norm(claudeArt.contents),
    norm(`---\npaths:\n  - "src/backend/core/domain/**"\n---\n\n${resolvedBody}`),
  );

  const cursorArt = find(arts, '.cursor/rules/');
  assert.equal(cursorArt.path, '.cursor/rules/domain-layer.mdc');
  assert.equal(
    norm(cursorArt.contents),
    norm(
      `---\ndescription: ${fm.description}\nglobs: src/backend/core/domain/**\nalwaysApply: false\n---\n\n${resolvedBody}`,
    ),
  );
});
