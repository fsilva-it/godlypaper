## What & why

<!-- What does this change, and what problem does it solve? -->

## Checklist

- [ ] `Scripts/test.sh` passes
- [ ] Pure logic changes have tests; AppKit-touching changes have a line in `docs/qa-checklist.md`
- [ ] No renderer internals leak above the `RendererCommand`/`RendererEvent` seam (see `docs/ARCHITECTURE.md`)
- [ ] Commits are signed off (DCO, `git commit -s`)
