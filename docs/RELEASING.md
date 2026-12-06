# Releasing GodlyPaper

## One-time setup

1. **Apple Developer Program** ($99/yr) → create a **Developer ID Application**
   certificate. Export as .p12; base64 it into the `MACOS_CERT_P12` secret
   (+ `MACOS_CERT_PASSWORD`).
2. **notarytool API key**: App Store Connect → Users & Access → Integrations →
   API key with Developer role. Store `ASC_KEY_ID`, `ASC_ISSUER_ID`, and the
   .p8 contents as `ASC_KEY_P8`.
3. **Sparkle keys**: run Sparkle's `generate_keys` once. Public key →
   `SPARKLE_PUBLIC_ED_KEY` secret AND baked into builds; private key →
   `SPARKLE_PRIVATE_ED_KEY` secret **plus an offline backup** — losing it
   strands every installed copy on the old feed signature; leaking it lets an
   attacker feed updates to the entire user base.
4. **Tap**: create `godlypaper/homebrew-tap`; add a fine-grained PAT with
   contents:write on that one repo as `TAP_PUSH_TOKEN`.
5. Put all secrets in the **`release` environment** with a required reviewer.
6. Enable GitHub Pages (gh-pages branch) — the Sparkle appcast lives there.
   The feed URL is baked into every binary; buy `godlypaper.app` and put the
   feed behind it *before* 1.0 if you ever want host independence.

## Cutting a release

```sh
git tag v0.1.0 && git push origin v0.1.0
```

The `release.yml` workflow tests, builds a universal-intent bundle, signs
(hardened runtime, Sparkle XPCs nested-first), notarizes + staples the DMG,
signs the update archive, regenerates `appcast.xml` on gh-pages, publishes
the GitHub Release, and bumps the tap cask. Without signing secrets it
produces an unsigned **draft** release instead (dev preview only).

Local dry run: `VERSION=0.1.0 Scripts/release.sh` (unsigned unless
`CODESIGN_ID`/ASC vars are set).

## After 75 GitHub stars

Submit to homebrew/cask (notability threshold). The cask template in
`packaging/` already satisfies the audit requirements (notarized, versioned
URL, sha256, zap stanza).

## Homebrew note

Homebrew ≥ 5 removes non-notarized casks from the official tap — notarization
is a hard gate, not polish. Never publish an unsigned build outside drafts.
