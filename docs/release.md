# Release Process

## Versioning

Spark follows [Semantic Versioning](https://semver.org/):

- **MAJOR** — breaking changes
- **MINOR** — new features, backward-compatible
- **PATCH** — bug fixes

## Creating a Release

1. **Update version numbers** in two files:

   - `project.yml` → `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` (build number). `Spark/Info.plist` reads both, never hard-code a version there
   - `site/index.html` → version badge in the header nav

1. **Commit the version bump:**

   ```bash
   git add project.yml site/index.html
   git commit -m "release: v0.x.x"
   ```

1. **Tag and push:**

   ```bash
   git tag v0.x.x
   git push && git push --tags
   ```

1. **GitHub Actions takes over:**

   The `release.yml` workflow automatically:
   - Runs the tests; a failing test stops the release
   - Builds dual-architecture binaries (arm64 + x86_64)
   - Packages each into a DMG
   - Creates a GitHub Release with auto-generated notes
   - Generates SHA256 checksums
   - Dispatches an update to the [Homebrew tap](https://github.com/konradmichalik/homebrew-tap) to update the cask

1. **Verify:**

   - Check the [Releases page](https://github.com/konradmichalik/spark/releases) for the new release
   - Check the [Homebrew tap](https://github.com/konradmichalik/homebrew-tap/blob/main/Casks/spark.rb) for updated checksums
   - Test installation: `brew update && brew install konradmichalik/tap/spark`

## Changelog

Release notes are auto-generated from commit messages between tags. Use conventional commit prefixes (`feat:`, `fix:`, `refactor:`, `docs:`, `chore:`) to ensure clean release notes.
