// Claude Code adapter.
//
// Emits Claude-dialect artifacts from a parsed canonical item:
//   skill -> .claude/skills/{{prefix}}<name>/SKILL.md  (name, description, argument-hint)
//   rule  -> .claude/rules/<name>.md                   (paths: from path-globs)
//
// Body invocation tokens are rendered the Claude way:
//   %%invoke%%  -> /{{prefix}}<name>   (slash command)
//   %%args%%    -> $ARGUMENTS
//
// Placeholders ({{...}}) are left intact here; generate.mjs resolves them centrally
// so fail-loud validation happens in one place.

function translateBody(body, name) {
  return body
    .replace(/%%invoke%%/g, `/{{prefix}}${name}`)
    .replace(/%%args%%/g, '$ARGUMENTS');
}

export function emitSkill(canonical, _config) {
  const { frontmatter: fm, body } = canonical;
  const lines = ['---', `name: {{prefix}}${fm.name}`, `description: ${fm.description}`];
  if (fm['argument-hint']) lines.push(`argument-hint: "${fm['argument-hint']}"`);
  lines.push('---');
  const contents = `${lines.join('\n')}\n\n${translateBody(body, fm.name)}`;
  return [{ path: `.claude/skills/{{prefix}}${fm.name}/SKILL.md`, contents }];
}

export function emitRule(canonical, _config) {
  const { frontmatter: fm, body } = canonical;
  const globs = fm['path-globs'] || [];
  const lines = ['---', 'paths:'];
  for (const g of globs) lines.push(`  - "${g}"`);
  lines.push('---');
  const contents = `${lines.join('\n')}\n\n${translateBody(body, fm.name)}`;
  return [{ path: `.claude/rules/${fm.name}.md`, contents }];
}
