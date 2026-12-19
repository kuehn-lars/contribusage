# AGENTS.md

**contribusage**: a native macOS menu bar app (Swift 6, SwiftUI, arm64) showing AI coding tool usage and GitHub contributions. `SPEC.md` says what to build; `llm-wiki/` records how it was built, why, and where work stands.

## Spec-driven development

1. Take the task from SPEC §17 and read the requirements it references. SPEC.md is long: grep for IDs (`FR-`, `NFR-`, `US-`) and section numbers. The principles in SPEC §2 override any task.
2. Write the tests first, then the smallest change that turns them green.
3. Tick the task. Where code and spec disagree, fix the wrong one in the same change; record a departure from the spec as an ADR in `llm-wiki/decisions/`.

## llm-wiki

- **Start of a chat:** read `llm-wiki/tools/wiki.sh context` (Claude Code prints it automatically), run `llm-wiki/tools/wiki.sh new-session <topic-slug> <agent-name>`, and open the pages from `llm-wiki/index.md` the prompt touches.
- **End of every turn:** rewrite `## Handover` in your session file and append to its `## Log`. If the repository changed, also update the pages that describe the change and their `updated:` date, append to `llm-wiki/log.md`, and run `llm-wiki/tools/wiki.sh lint` until it is clean.
- **New pages:** start from `llm-wiki/_templates/`, list them in `index.md`, link as `[[modules/core]]`, and cite the spec by ID instead of restating it.
- **Privacy:** the vault is public, so it describes the project only. Personal details (names, accounts, local paths, usage numbers, the conversation) go in the gitignored session file; secrets go nowhere.

## Commands

| Purpose | Command |
|---|---|
| Tests | `swift test --package-path Packages/ContribusageKit -Xswiftc -warnings-as-errors` (one target: `--filter ContribusageClaudeCodeTests`) |
| Build the app | `xcodebuild -project Contribusage.xcodeproj -scheme Contribusage -configuration Debug -derivedDataPath .build/xcode build` |
| Swift lint | `swift format lint --strict -r App Packages` |
| Wiki lint | `llm-wiki/tools/wiki.sh lint` |
| Wiki tooling test | `llm-wiki/tools/test-wiki.sh` (after changing `wiki.sh`) |
