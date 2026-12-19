# Contributing to RelicLens

Thanks for helping make RelicLens the best free Warframe tool for Mac players. Contributions from people and from AI coding agents are both welcome, and both follow the same rules.

## The rules everyone follows

**[`AGENTS.md`](AGENTS.md)** is the single rulebook: the fair-play rules, how to claim work, how to build and test, the definition of done, and how to hand off. Please read it before opening a pull request, even if you're a person.

The short version of fair play: RelicLens only reads the screen and Warframe's `EE.log`. It never reads game memory, injects code, sends input to the game, or uses private DE APIs. Pull requests that break this are closed, however useful the feature.

## Ways to help

- **Test and report.** Play with RelicLens and [open an issue](../../issues/new/choose) when it misreads something. Attach the files from **Last scan → Show debug files** (`last_scan.png` and `last_scan.txt`) and say your screen resolution and in-game UI scale. Check the screenshot first: it may show your name or chat. Crop or blur anything you don't want public.
- **Pick a task.** [`docs/TASKS.md`](docs/TASKS.md) lists open work. Tasks marked `game` need someone who can test in Warframe on a Mac.
- **Improve the docs.** Clear install and troubleshooting steps help every player.
- **Share research.** Data sources, screen layouts, EE.log lines: add findings with sources to [`docs/RESEARCH.md`](docs/RESEARCH.md).

## Making a change

1. Read [`docs/HANDOFF.md`](docs/HANDOFF.md) for the current state.
2. Claim a task in `docs/TASKS.md` on a new branch named `<task-id>-<slug>`, and open a draft pull request.
3. Build with `./build.command` (macOS 14+ and Xcode or the Command Line Tools). Run the compile check and tests in `AGENTS.md` section 4.
4. Update `CHANGELOG.md` (Unreleased), `README.md` if players will notice the change, and add a session-log entry to `docs/HANDOFF.md`.
5. Mark the pull request ready for review. The maintainer merges and releases.

## Using AI agents

You're welcome to work with Claude, Codex, Copilot, Cursor, Gemini, Aider or any other agent. Most of them read `AGENTS.md` automatically; for others, point them at it. Please:

- say in the pull request which agent and model helped, and credit it with a commit trailer (`Co-Authored-By:` or `Assisted-by:`)
- review what the agent wrote: you're responsible for your pull request
- never let an agent claim something works in-game unless a person tested it

## Licence

RelicLens is GPL-3.0. By contributing, you agree your contribution is licensed under the GPL-3.0 too.
