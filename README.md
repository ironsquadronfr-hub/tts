# Releases of the Star Wars: Legion mod (loader)

This branch holds the releases the loader shell installs, served from
raw.githubusercontent.com (one host: TTS 2.0 asks players for network access
once per host).

- `<version>/` — one folder per release (manifest.json, brain.lua, ui.xml,
  objects.jsonl). A published folder never changes.
- `beta.json`, `stable.json` — `{"version": "<folder>"}`: the release each
  channel installs.

Publish a Beta with the "Publish Beta" workflow; a Stable is only ever a Beta
promoted with the "Promote to Stable" workflow (approval required).
