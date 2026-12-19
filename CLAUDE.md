# RelicLens: notes for Claude

The shared rules, workflow and project facts for every agent are in `AGENTS.md`, imported here:

@AGENTS.md

## Claude-specific notes

- Follow `AGENTS.md` exactly. Put anything that applies to all agents there, not here.
- Start every session with `docs/HANDOFF.md` and `docs/TASKS.md`, and end it with a session-log entry in `docs/HANDOFF.md` (`AGENTS.md` section 8).
- When working on the maintainer's Mac in Claude Code, the repo's git identity is already set to `Aprexer <Aprexer@users.noreply.github.com>`. End commit messages with the `Co-Authored-By:` trailer for the model you're running as.
- Claude's computer-use tools can't see or click Warframe or other CrossOver windows. Ask the maintainer to test in-game and read `debug/last_scan.*` for results.
- `./build.command` quits and relaunches the maintainer's running RelicLens. Ask before running it while they may be playing.
