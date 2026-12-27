# Bézierio: project rules

Developer notes: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). Plans: [docs/ROADMAP.md](docs/ROADMAP.md).

- **Locale:** every key in `locale/en/Bezierio.cfg` has a `;` comment right above
  it saying which element it's for and what that element does. Add one for each
  new key, and update it when an element's behaviour changes (see
  DEVELOPMENT.md, Locale).
- **Release showcase:** from the release after 0.4.0 on, a feature or change that a
  preset can show comes with one or more new presets showing it, among the built-in
  ones, in `Built-in/release showcase/vX.Y.Z` (the version it's released in). Leave
  the folders of earlier releases as they are. See DEVELOPMENT.md, Built-in presets.
