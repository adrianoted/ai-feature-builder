# Core rules

No architecture-agnostic rule ships in the core builder yet.

Rules are inherently pattern- and layer-specific — a rule only earns its keep when it can
name the layers, paths, and constraints of a concrete architecture. The core builder ships only
architecture-agnostic material, so it carries skills but no rules today.

The rule **engine** is fully supported: the generator, the manifest schema, and the installer
all handle `type: "rule"` items exactly as before. Rules simply live in **packs** now.

For a worked example of authoring rules — canonical `rule.md` format, `path-globs`, and the
`rules-backend` group — see the Clean Architecture pack:

    examples/clean-architecture/rules/

To ship an agnostic core rule in the future, add its `src/rules/<id>/rule.md` here and register
it in the core `manifest.json`.
