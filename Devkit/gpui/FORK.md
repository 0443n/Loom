# GPUI fork

GPUI comes from the `telegram` branch of [TelegramMessenger/gpui](https://github.com/TelegramMessenger/gpui). `Cargo.toml` pins a commit.

1. Commit the change to `telegram` in a clone of the fork, one feature per commit. Try it in Loom before pushing with `cargo build --config 'patch."https://github.com/TelegramMessenger/gpui".gpui.path="/path/to/gpui/crates/gpui"'` and one such `--config` for every other GPUI crate you changed.
2. Push `telegram`. Never force-push it, because Loom pins its commits.
3. Set the new commit as `rev` on every GPUI line in `Cargo.toml`, run `cargo build` to update `Cargo.lock`, then `cargo test`.
4. Commit both files to Loom, through a PR if the change needs review.

To update from upstream, merge `main` of [zed-industries/gpui](https://github.com/zed-industries/gpui) into `telegram` and name the upstream commit in the merge message. The first base is `ae352876787d0f3ec39592b7ba8fc6186eb4700e`.
