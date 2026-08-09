// Generator engine: parse a canonical skill/rule, dispatch to the enabled per-agent
// adapters, and resolve every {{placeholder}} from the target's ai-feature-builder.config.json.
//
// Fail-loud contract (docs/00-conventions.md §1): an unknown placeholder, a placeholder
// with inner spaces, or a placeholder whose config value is missing throws — the generator
// never ships an unresolved {{...}} token or partial output.

import * as claude from './adapters/claude.mjs';
import * as cursor from './adapters/cursor.mjs';
import * as generic from './adapters/generic.mjs';

const ADAPTERS = { claude, cursor, generic };

// Frozen placeholder set → config resolver. No token outside this map is valid.
const RESOLVERS = {
  prefix: (c) => c.prefix,
  backend_src: (c) => c.paths?.backend_src,
  frontend_src: (c) => c.paths?.frontend_src,
  spec_dir: (c) => c.paths?.spec_dir,
  base_branch: (c) => c.git?.base_branch,
  api_prefix: (c) => c.api?.prefix,
  trello_board: (c) => c.trello?.board,
  trello_prefix: (c) => c.trello?.prefix,
  // Layer topology (pack-only). Paths from the repo root, NOT relative to backend_src —
  // that is what lets a frontend-only or single-module target use a layered pack at all.
  domain_dir: (c) => c.layers?.domain,
  application_dir: (c) => c.layers?.application,
  infrastructure_dir: (c) => c.layers?.infrastructure,
  presentation_dir: (c) => c.layers?.presentation,
  composition_dir: (c) => c.layers?.composition,
  tests_dir: (c) => c.layers?.tests,
};

const PLACEHOLDER_RE = /\{\{([^}]*)\}\}/g;

/** Strip a single pair of matching surrounding quotes. */
function unquote(v) {
  const m = v.match(/^"(.*)"$/) || v.match(/^'(.*)'$/);
  return m ? m[1] : v;
}

/** Parse the neutral YAML frontmatter block (scalars + block lists only). */
function parseFrontmatter(fmLines) {
  const fm = {};
  let i = 0;
  while (i < fmLines.length) {
    const line = fmLines[i];
    if (!line.trim()) {
      i += 1;
      continue;
    }
    const m = line.match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
    if (!m) throw new Error(`Malformed frontmatter line: "${line}"`);
    const key = m[1];
    const inline = m[2].trim();
    if (inline === '') {
      // Possible block list: following lines "  - item".
      const list = [];
      let j = i + 1;
      while (j < fmLines.length && /^\s*-\s+/.test(fmLines[j])) {
        list.push(unquote(fmLines[j].replace(/^\s*-\s+/, '').trim()));
        j += 1;
      }
      if (list.length) {
        fm[key] = list;
        i = j;
        continue;
      }
      fm[key] = '';
      i += 1;
    } else {
      fm[key] = unquote(inline);
      i += 1;
    }
  }
  return fm;
}

/** Split a canonical file into { frontmatter, body }. Body has leading blank lines trimmed. */
export function parseCanonical(text) {
  const lines = text.split(/\r?\n/);
  if (lines[0]?.trim() !== '---') {
    throw new Error('Canonical file must start with a YAML frontmatter fence (---)');
  }
  let i = 1;
  const fmLines = [];
  while (i < lines.length && lines[i].trim() !== '---') {
    fmLines.push(lines[i]);
    i += 1;
  }
  if (i >= lines.length) {
    throw new Error('Unterminated frontmatter (missing closing ---)');
  }
  const body = lines.slice(i + 1).join('\n').replace(/^\n+/, '');
  return { frontmatter: parseFrontmatter(fmLines), body };
}

/** Resolve every {{placeholder}} in text from config; throw on any unresolved token. */
export function substitute(text, config) {
  return text.replace(PLACEHOLDER_RE, (match, rawKey) => {
    const key = rawKey.trim();
    if (rawKey !== key) {
      throw new Error(`Malformed placeholder "${match}": no inner spaces allowed`);
    }
    const resolver = RESOLVERS[key];
    if (!resolver) {
      throw new Error(`Unknown placeholder "{{${key}}}"`);
    }
    const value = resolver(config);
    if (value === undefined || value === null) {
      throw new Error(`Missing config key for placeholder "{{${key}}}"`);
    }
    return String(value);
  });
}

/**
 * Generate every artifact for a canonical item across the config's enabled agents.
 * @param {string} canonicalText - raw canonical file contents
 * @param {object} config - resolved ai-feature-builder.config.json
 * @param {'skill'|'rule'} type - item type from the manifest
 * @returns {{path: string, contents: string}[]}
 */
export function generate(canonicalText, config, type) {
  if (type !== 'skill' && type !== 'rule') {
    throw new Error(`Unknown item type "${type}" (expected "skill" or "rule")`);
  }
  const canonical = parseCanonical(canonicalText);
  const out = [];
  for (const agent of config.agents || []) {
    const adapter = ADAPTERS[agent];
    if (!adapter) throw new Error(`Unknown agent "${agent}" in config.agents`);
    const emit = type === 'skill' ? adapter.emitSkill : adapter.emitRule;
    for (const artifact of emit(canonical, config)) {
      out.push({
        path: substitute(artifact.path, config),
        contents: substitute(artifact.contents, config),
      });
    }
  }
  return out;
}
