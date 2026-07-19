// Cursor adapter.
//
// Emits Cursor-dialect artifacts from a parsed canonical item:
//   skill -> .cursor/skills/{{prefix}}<name>/SKILL.md  (name, description)
//   rule  -> .cursor/rules/<name>.mdc                  (description, globs, alwaysApply)
//
// Rule frontmatter mirrors Cursor's contract:
//   - path-globs present -> globs: <comma-joined>, alwaysApply: false
//   - path-globs absent  -> no globs line,         alwaysApply: true
//
// Body invocation tokens are rendered the Cursor way:
//   %%invoke%%  -> the `{{prefix}}<name>` skill
//   %%args%%    -> the arguments you provide
//
// Placeholders ({{...}}) are left intact here; generate.mjs resolves them centrally.

function translateBody(body, name) {
  return body
    .replace(/%%invoke%%/g, `the \`{{prefix}}${name}\` skill`)
    .replace(/%%args%%/g, 'the arguments you provide');
}

export function emitSkill(canonical, _config) {
  const { frontmatter: fm, body } = canonical;
  const lines = ['---', `name: {{prefix}}${fm.name}`, `description: ${fm.description}`, '---'];
  const contents = `${lines.join('\n')}\n\n${translateBody(body, fm.name)}`;
  return [{ path: `.cursor/skills/{{prefix}}${fm.name}/SKILL.md`, contents }];
}

export function emitRule(canonical, _config) {
  const { frontmatter: fm, body } = canonical;
  const globs = fm['path-globs'] || [];
  const lines = ['---', `description: ${fm.description}`];
  if (globs.length) {
    lines.push(`globs: ${globs.join(',')}`, 'alwaysApply: false');
  } else {
    lines.push('alwaysApply: true');
  }
  lines.push('---');
  const contents = `${lines.join('\n')}\n\n${translateBody(body, fm.name)}`;
  return [{ path: `.cursor/rules/${fm.name}.mdc`, contents }];
}
