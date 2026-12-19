# RelicLens: instructions for GitHub Copilot

Read and follow `AGENTS.md` at the repository root. It holds the rules for every contributor, people and AI agents alike. The essentials:

- **Fair play (never break these):** only read the screen and Warframe's `EE.log`. No game-memory reading, no injection or hooking, no input sent to the game, no private DE APIs. warframe.market account actions need OAuth or a pasted token stored in the Keychain, never a password.
- **Stack:** plain Swift 5, macOS 14+, Apple frameworks only, built with one `swiftc` call (`build.command`). No Xcode project and no third-party packages.
- **Workflow:** one task from `docs/TASKS.md` per branch and pull request. Update `CHANGELOG.md` (Unreleased), `README.md` for anything user-visible, and add a session-log entry to `docs/HANDOFF.md`.
- **Testing:** run the compile check in `AGENTS.md` section 4. Anything that depends on the game screen must be tested in-game by a person, so list it under "Needs in-game test" in the PR.
