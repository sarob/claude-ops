# claude-ops

A zero-dependency bash dashboard for managing Claude Code's operational files across all your projects.

See where your CLAUDE.md, MEMORY.md, and conversation logs live. Track what Claude knows about each project. Clean up old session logs.

## Why

Claude Code scatters files across `~/.claude/`:
- **CLAUDE.md** files in each repo (instructions Claude follows)
- **MEMORY.md** files in `~/.claude/projects/` (auto-memory, what Claude remembers)
- **Conversation logs** (.jsonl) that grow unbounded

This script gives you a single view across all projects.

## Install

```bash
curl -o claude_ops.sh https://raw.githubusercontent.com/sarob/claude-ops/main/claude_ops.sh
chmod +x claude_ops.sh
```

Or clone and run:

```bash
git clone https://github.com/sarob/claude-ops.git
cd claude-ops
./claude_ops.sh
```

## Configuration

The script assumes your repositories live in `~/repositories/`. If your repos are elsewhere, edit the `REPOS_DIR` variable at the top of the script:

```bash
REPOS_DIR="$HOME/repositories"  # Change this to your repos directory
```

## Usage

```bash
./claude_ops.sh              # Full dashboard (status + files + logs)
./claude_ops.sh status       # Quick status summary
./claude_ops.sh logs         # Conversation log details
./claude_ops.sh memory       # Auto-memory files (MEMORY.md + topics)
./claude_ops.sh files        # CLAUDE.md and MEMORY.md file locations
./claude_ops.sh clean        # Interactive log cleanup per project
./claude_ops.sh clean --dry  # Preview cleanup without deleting
```

### status

At-a-glance view of all projects with memory coverage and log sizes.

```
Claude Code Operations — Status

  Auto Memory: ENABLED

  Project                   Memory    Logs       Log Size
  ─────────────────────────────────────────────────────────
  my-webapp                 [C|M]     3      5.8 MB
  api-server                [C|M]     7      44.3 MB
  side-project              [—|—]     2      2.8 MB
  ~global                   [C|—]     4      2.3 MB
  ─────────────────────────────────────────────────────────
  TOTAL                             16     55.2 MB

  Legend: C = CLAUDE.md  M = MEMORY.md  — = missing
```

### files

Shows the full path of every CLAUDE.md and MEMORY.md so you can open and review them.

```
Claude Code Operations — File Locations

  Global
    CLAUDE.md:  42 lines, 1.8 KB
    /Users/you/.claude/CLAUDE.md

  my-webapp
    CLAUDE.md:  85 lines, 3.2 KB
    /Users/you/repositories/my-webapp/CLAUDE.md
    MEMORY.md:  60 lines, 2.1 KB
    /Users/you/.claude/projects/-Users-you-repositories-my-webapp/memory/MEMORY.md

  api-server
    CLAUDE.md:  120 lines, 4.5 KB
    /Users/you/repositories/api-server/CLAUDE.md
    MEMORY.md:  45 lines, 1.6 KB
    /Users/you/.claude/projects/-Users-you-repositories-api-server/memory/MEMORY.md
    └─ debugging.md:  30 lines
      /Users/you/.claude/projects/-Users-you-repositories-api-server/memory/debugging.md
```

### logs

Details on conversation logs per project: session count, total size, date range, and the 3 largest sessions.

```
Claude Code Operations — Conversation Logs

  my-webapp
    Sessions: 3    Size: 5.8 MB    Range: 2025-11-01 → 2026-02-15
    Largest sessions:
      a1b2c3d4…  3.2 MB  (2026-02-15)
      e5f6a7b8…  1.8 MB  (2026-01-20)
      c9d0e1f2…  800.0 KB  (2025-11-01)
```

### memory

Shows only auto-memory files (MEMORY.md and topic files like `debugging.md`).

### clean

Interactive per-project log cleanup. Warns you if a project has no CLAUDE.md or MEMORY.md before deleting.

```
Claude Code Operations — Log Cleanup

  side-project
    Sessions: 2    Size: 2.8 MB    Memory docs: NO
    ⚠  No CLAUDE.md or MEMORY.md — review logs before deleting
    Delete 2 log files? (y/N)
```

Use `--dry` to preview without deleting.

## Requirements

- bash
- macOS (uses `stat -f` for file sizes — Linux `stat` has different flags)

## Platform Note

This script uses macOS-specific `stat -f%z` for file sizes. On Linux, you'd need to swap to `stat -c%s` or `stat --format=%s`. A PR to add cross-platform support is welcome.

## License

MIT
