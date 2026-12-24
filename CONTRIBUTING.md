# Contributing to Loom

Open pull requests against `main`. Only finished work, no drafts. The [house rules](README.md#contributing) apply to every change:

- **No unsafe code**, not for speed and not in tests or benches. `scripts/unsafe-diff.sh` checks the lines you add.
- No comments in code; clear names instead.
- No product views in the engine: new element kinds are generic primitives only, and product visuals go in a host prelude. `Tests/Fixtures/element-kinds.json` only shrinks.
- A performance change states its measured before and after numbers, in Release.

Run the tests with `swift test`.

**One open pull request per person in this repository**, also while it waits for our review (since 24 December 2026). Open the next one when it is merged or closed. Requests that were already open that day stay. Put small fixes that belong together into one request.

## What is needed now

The goal is the full Telegram app on Linux and Windows. The tasks are in [telegram-macos#1244](https://github.com/TelegramMessenger/telegram-macos/issues/1244). In Loom, work that this app needs in order to open its screens comes first.

The perf arena is closed for now. The points it paid stay. Its tools remain in [`tools/arena`](tools/arena/README.md).
