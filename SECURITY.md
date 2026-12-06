# Security Policy

## Reporting a vulnerability

Please use GitHub's **private vulnerability reporting** on this repository
(Security → Report a vulnerability). You should get a first response within a
week. Please do not open public issues for security reports.

## Scope notes

- Wallpaper packages are untrusted input: the importer rejects path traversal,
  symlinks, oversized archives, and executables; web wallpapers run with
  network access blocked by default (`web.allowNetwork`). Bypasses of any of
  these are in scope.
- The gallery index is untrusted input to the app; slug/URL/size validation
  bypasses are in scope.
- Sparkle update integrity relies on the EdDSA key; anything enabling feed or
  package substitution is critical.
