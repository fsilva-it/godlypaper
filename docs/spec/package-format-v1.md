# GodlyPaper Package Format — v1

> This specification and `schemas/manifest.v1.schema.json` are released under
> **CC0-1.0**: any tool may implement the format without restriction.
> (The GodlyPaper app itself is GPL-3.0.)

## Physical format

A wallpaper package is either a **directory** (development-friendly) or a
**zip archive with the `.godlypaper` extension** (distribution form — a plain
zip of the folder contents with `manifest.json` at the zip root, not nested).
Double-clicking a `.godlypaper` file opens the app and imports it.

Installed library layout: `~/Library/Application Support/GodlyPaper/Wallpapers/<uuid>/`
— always unpacked folders. Every import path normalizes into this shape.

## `manifest.json`

Authoritative schema: [`schemas/manifest.v1.schema.json`](../../schemas/manifest.v1.schema.json)
(JSON Schema 2020-12; used by both the app and gallery CI). Highlights:

| Field | Rules |
|---|---|
| `schema` | Integer, `1`. Bumped only on breaking changes; app refuses newer schemas with an "update GodlyPaper" message. |
| `id` | Slug `[a-z0-9-]{3,64}`. Gallery uniqueness = registry directory name. Not reverse-DNS. |
| `type` | `video` \| `web` (v1). `shader`, `scene` reserved. |
| `entry` | Relative path, no `..`/absolute. Video: `.mp4/.mov/.m4v` (HEVC recommended for hardware decode). Web: `index.html`. |
| `preview` | Static JPEG/PNG ≤ 512 KB, 16:10 recommended. Required for gallery; auto-generated for local imports. |
| `contentRating` | `everyone` \| `questionable` \| `mature` (WE-compatible). Gallery v1 accepts `everyone` only. |
| `license` | SPDX id. Required for gallery; local imports default `UNLICENSED`. |
| `web.allowNetwork` | Default **false** — the app blocks all non-file navigation. Shown as a privacy badge in the gallery. |
| `fit` | `fill`(default) \| `fit` \| `stretch` \| `center` — video only. |

## User properties

`properties` maps property ids to WE-compatible descriptors so Wallpaper
Engine web wallpapers import losslessly:

| GodlyPaper type | WE type | Extra fields |
|---|---|---|
| `color` | color | `default` (`"r g b"` floats, WE format) |
| `slider` | slider | `min`, `max`, `step`, `default`, `suffix` |
| `bool` | checkbox | `default` |
| `choice` | combo | `options: [{label, value}]`, `default` |
| `text` | textinput | `default`, `maxLength` |
| `file` | file/texture | `fileType`, `default` |

Unknown descriptor fields are **preserved verbatim** (WE `condition`
expressions, `directory`, `shortcut` — parsed forward-compatibly, ignored in
v1). Values are delivered to web wallpapers WE-shaped:
`{ key: { value: <primitive> } }`, initial full set after load, deltas after.

## Import paths (all normalize into the library)

1. `.godlypaper` zip / folder with `manifest.json` → validate schema, copy in.
2. **WE web/video wallpaper** (`project.json`) → auto-convert
   (`title→title`, `file→entry`, `preview→preview`,
   `general.properties→properties`, `contentrating→contentRating`,
   workshop id → `source.workshopId`; original `project.json` kept;
   `source.kind = "we-import"`). WE *scene* (`scene.pkg`) is rejected with a
   friendly "not supported yet".
3. Bare `.mp4/.mov/.m4v` → wrapped (title from filename, `fit: fill`,
   muted, preview frame generated). WebM/MKV rejected with a clear error
   (AVFoundation cannot demux them).
4. Folder containing `index.html` → wrapped as `web`.

## Security rules (enforced by app + gallery CI)

- Zip extraction is traversal-safe: entries with `..`, absolute paths, or
  symlinks are rejected.
- No executables inside packages.
- `web.allowNetwork: true` flags the package for manual review in the gallery.
