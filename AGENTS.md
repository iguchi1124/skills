# AGENTS.md

This repository is one [Agent Plugins 1.1.0](https://agent-plugins.org/specification) plugin. The repository root is the plugin root.

## Plugin rules

- `plugin.json` is a closed schema. Use only the fields the 1.1.0 specification defines, and keep `$schema` at `https://agent-plugins.org/schemas/1.1.0/plugin.schema.json`.
- Components live at fixed locations: skills in `skills/`, MCP servers in `mcp.json`, hooks in `hooks.json`. `plugin.json` cannot relocate them.
- `assets/` is reserved by the specification. Put nothing there except the paths it defines, such as `assets/icon.png`.
- Client-specific files go in a top-level directory named for that client's reverse-domain namespace, and client-specific manifest data under `extensions` in `plugin.json`.

## Skill rules

- One skill per directory: `skills/<name>/SKILL.md`. Clients discover only immediate children of `skills/`, so do not nest skills.
- Each skill follows the [Agent Skills specification](https://agentskills.io/specification). The `name` in the frontmatter must equal the directory name: 1-64 characters of lowercase letters, digits, and hyphens, with no leading, trailing, or consecutive hyphens.
- Paths inside a skill stay inside that skill's directory, so that the skill still works when it is installed on its own.

## Local install

`./install.sh` symlinks every skill into the local skill directories; `./install.sh --uninstall` removes those links. Run it after adding, renaming, or removing a skill. See `README.md` for details.
