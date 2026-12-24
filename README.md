# skills

Personal agent skills, packaged as an [Agent Plugins 1.1.0](https://agent-plugins.org/specification) plugin.

## Layout

```text
.
├── plugin.json        # plugin manifest
├── skills/
│   └── <name>/
│       └── SKILL.md   # one directory per skill
└── install.sh         # local installer
```

The repository root is the plugin root. Each skill follows the [Agent Skills specification](https://agentskills.io/specification).

## Install locally

```sh
./install.sh
```

This symlinks every skill into `~/.claude/skills` (Claude Code) and `~/.agents/skills` (Codex and other Agent Skills clients). Because the installed skills are links, edits in this repository take effect without reinstalling. Run it again after adding, renaming, or removing a skill.

An entry that already exists in a skill directory and was not created by this installer is left untouched and reported; the script then exits with status 1.

To choose the destinations yourself, set `SKILL_DIRS` to a colon-separated list of directories. For example, to install for Claude Code only:

```sh
SKILL_DIRS="$HOME/.claude/skills" ./install.sh
```

## Uninstall

```sh
./install.sh --uninstall
```

This removes only the links that point into this repository.

## Add a skill

1. Create `skills/<name>/SKILL.md` with `name` and `description` frontmatter. `name` must equal the directory name.
2. Run `./install.sh`.
