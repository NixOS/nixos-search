# NixOS Search — Astro/Svelte frontend

The search frontend (`search.nixos.org` rewrite) built on Astro + Svelte 5.
Querying Elasticsearch (schema 48, `flake-info/src/elastic.rs`), one merged
index per channel, `type` discriminator.

## Architecture

- `src/components/search/Search.svelte` — root search island. Debounced
  search + typeahead, scope tabs (All / Packages / Options / Functions /
  Documentation), keyboard navigation (`/` + `Ctrl+K` focus, `↑/↓/Enter`,
  double-`Esc` clear), URL param sync (`?query=&type=&channel=&repo=`),
  flake-ref chips, per-result expansion, channel selector.
- `src/components/search/TypeaheadSuggestions.svelte` and `ResultCard.svelte`
  render the dropdown and result cards. `Icon.svelte` inlines the MDI path
  data (unplugin-icons compiles for Astro only — the hardcoded `~icons/`
  alias cannot emit Svelte components).
- `src/search/query.ts` — ES DSL builder transcribed from legacy
  `frontend/src/Search.elm`: cross-fields multi_match (attr/programs boosts),
  wildcard clauses, `must_not` for `-word` negation, unified `type` filter,
  per-scope field sets.
- `src/search/flake-ref.ts` — parser for Nix flake URIs
  (`github:O/R#attr`, `nixpkgs#hello`, `#programs.discord.enable`,
  URLs, `/nix/store`). Registry ids (`nixpkgs`, `home-manager`,
  `nix-darwin`) resolve to concrete VCS sources.
- `src/settings.svelte.ts` — user settings (`system/dark/light` appearance,
  `best-match` vs alphabetical sorting, app-icons on/off), persisted in
  `localStorage["nixos-search:settings"]`, consumed by Search + Settings
  components. `styling.css` maps `dark:` variants to `[data-theme]` set by a
  pre-paint inline script in `Layout.astro`.
- `src/actions/index.ts` — server actions (`search`, `autocomplete`,
  `getItem`) bridging the browser to Elasticsearch so credentials never
  enter the client bundle. Documentation results come from the content
  collection (`src/content/docs`). Without credentials the actions serve
  offline fixtures (`src/actions/fixtures.ts`) so `astro dev` runs.

## Environment (server-side only)

| Var | Default | Notes |
|---|---|---|
| `ES_URL` | `https://search.nixos.org/backend` | ES base URL |
| `ES_USERNAME` / `ES_PASSWORD` | unset | absent → offline fixtures |
| `ES_SCHEMA_VERSION` | `48` | index alias version |
| `ES_FUNCTIONS_INDEX` | unset | overrides function index |
| `NIXOS_CHANNELS` | `["26.05","unstable"]` | JSON list, injected by `flake.nix#nixosChannels` at build |

Indices: `latest-<schema>-nixos-<channel>` (CI import workflow naming).
Functions have no upstream mapping/mapping yet: queries ride the merged
channel index unless `ES_FUNCTIONS_INDEX` points at a dedicated one.

## Development

```sh
npm run dev     # search + fixtures (no ES creds needed)
npm run build   # production build (netlify adapter)
npm run check   # astro check
```
