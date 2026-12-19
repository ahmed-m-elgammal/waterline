# __LANE__

Owned by the __LANE__ lane. Read `docs/MODULE_CONTRACT.md` first: it says what you may read, what you
may write, and what you must ask for. Find the lane's first read and its
verification step in the [WATERLINE skill index](../../skills/README.md).

## Before you write code

1. Your module is `src/__LANE__/`. Do not edit another lane's directory, `src/core/`, `src/view/`, or
   `data/core/`.
2. If you need a new field on a screen, stop and ask the architect. That is the firewall.
3. If you need a new effect op, intent verb or def type, stop and ask the architect.

## Tests

Two files are generated here and both run in CI automatically. You never edit `tools/ci.sh` or
`tests/run_tests.gd`.

- `lane___LANE___tests.gd`: discovered by `tests/run_tests.gd`. Declare `const CHECKS := <n>` and keep
  it equal to the number of assertions that actually run. The build fails if the two disagree, which
  is the point: a test that stops running must not look green.
- `test___LANE__.gd`: a `SceneTree` script run in its own process, for work that needs its own
  `user://` tree or a real socket. Exit 0 for pass, 1 for fail.

Run `GODOT=/path/to/godot bash tools/ci.sh` until it is green, then bundle the branch for the
architect. Lanes do not push.
