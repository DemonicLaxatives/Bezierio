# Bézierio

A Factorio 2.1 mod for building walls, floors, power lines, turrets, belts, pipes
and rails along a curve.

**Using the mod:** see [mod-portal/faq.md](mod-portal/faq.md), the player's guide. It
is the mod portal's FAQ tab; the page itself is
[mod-portal/description.md](mod-portal/description.md).

This README is for working on the mod.

## Repository

```
info.json, control.lua, data.lua, ...   the mod (see docs/DEVELOPMENT.md, Layout)
scripts/          runtime code: state, jobs, planner, executor, GUI, layers
prototypes/       items, custom inputs, sprites, styles
locale/en/        texts; every key commented (see docs/DEVELOPMENT.md, Locale)
migrations/       save upgrades
graphics/         icons
tests/            unit tests (plain Lua) and game test scenarios
docs/             DEVELOPMENT.md (how it works), ROADMAP.md (what's next)
mod-portal/       the mod portal page: description, FAQ, summary, images (with
                  their order and portal ids)
pyproject.toml    pins the release tooling, fmr (factorio-mod-release), and its settings
.github/          CI and release workflows
```

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the mod works: storage,
the per-tick job runner, the planner's stages, building, the GUI and the tests.
[docs/ROADMAP.md](docs/ROADMAP.md) lists what's left to do.
[CLAUDE.md](CLAUDE.md) holds project rules for AI assistants (and people).

## Running it

Link or copy the repository into your Factorio mods folder as `Bezierio` and
enable it. The `tests/` folder and the repository files (`docs/`, `mod-portal/`,
`pyproject.toml`, `CLAUDE.md`) don't belong in a release zip.

## Tests

```sh
tests/unit/run_all.sh          # unit tests: plain Lua 5.4, no game needed
tests/run.sh <scenario> [mods] # one game scenario headless (smoke, points, drawings,
                               # layers, build, types, paths, feeds, rails; mods: space-age
                               # quality elevated-rails)
tests/run_all.sh               # everything: unit tests, every scenario (some also
                               # with the DLC), the save migration test
tests/run.sh bench             # timing (BENCH lines in the log); bench-drawings: with
                               # 1,000 drawings
tests/lint/check.sh            # type check with the Lua language server and the API stubs
python3 tests/lint/locale_keys.py   # every locale key the code names exists
uv run pytest tests/lint                     # the lint scripts' tests
```

CI (`.github/workflows/ci.yml`) runs the unit tests, the lint and the Python tests
on pushes to `main` and on pull requests. For the lint locally: `LUALS=` the
`lua-language-server` binary (the VS Code extension has one), `LUALS_LIBRARY=` a
folder made with `npx factoriomod-debug luals-addon --online 2.1.28 <folder>`.

The game tests need a local Factorio 2.1 (`FACTORIO=/path/to/bin/x64/factorio`,
default `~/Games/factorio/bin/x64/factorio`) and run in a throwaway config and mod
folder, so they don't touch your game. The DLC runs need the Space Age data.
See docs/DEVELOPMENT.md, Testing, for what each test checks and how to add one.

## Releasing

Releases and the mod portal page are done with `fmr`, from
[factorio-mod-release](https://github.com/DemonicLaxatives/factorio-mod-release)
(its README has the details). `pyproject.toml` pins its version (`uv sync` installs
it) and holds Bezierio's settings: the zip gets `lib.debug = false` in
`scripts/debug.lua`.

1. Put the release's changes in `changelog.txt` under the top section, which
   stays `Version: 0.0.0` while unreleased.
2. `uv run fmr bump --version X.Y.Z`: sets the version in `info.json` and on that
   section, with today's date (fails if the changelog isn't ready).
3. Commit, then `uv run fmr tag release [X.Y.Z]`: validates, pushes the branch,
   then tags HEAD `vX.Y.Z` and pushes the tag.

The release workflow (`.github/workflows/release.yml`) then validates the tag and
the repository, builds `Bezierio_X.Y.Z.zip` (`git archive`, leaving out what
`.gitattributes` marks `export-ignore`; the same bytes locally and in CI), runs
the unit tests and the lint on the unpacked zip, makes a GitHub release with the
changelog section as notes, and uploads the zip to the mod portal.

To try it locally: `uv run fmr package --out dist` and
`uv run fmr validate --tag vX.Y.Z --zip dist/Bezierio_X.Y.Z.zip`.

## The mod portal page

`mod-portal/` is the page's one source of truth: `summary.txt`, `description.md`,
`faq.md`, and `images/` (shown in the order of `images/order.txt`; videos stay
out of it and are linked in this repository). `uv run fmr tag portal [name]`
pushes a tag `portal-<name>` (default: today's date), and
`.github/workflows/portal.yml` brings the page in line, between releases too:
images (their portal ids are committed back to `images/mod-portal-ids.json`),
then the texts that differ. `uv run fmr images --dry-run` and
`uv run fmr details --dry-run` show what would change (any non-empty
`FACTORIO_API_KEY` will do).

The repository secret `FACTORIO_API_KEY` needs "ModPortal: Edit Mods" for the
page and "ModPortal: Upload Mods" for releases: one secret with both.

## Contributing

Feedback and crash logs are welcome on the mod portal or on GitHub. Before a pull
request, run `tests/run_all.sh`; for new texts, follow the locale rule in
docs/DEVELOPMENT.md.

## License

MIT, see [LICENSE](LICENSE).
