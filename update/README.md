# BlankSound release updates

The bundled helper checks the [latest stable manifest](https://github.com/tbhworld/BlankSound/releases/latest/download/BlankSound-updates.json) on startup and every 12 hours when automatic checks are enabled. Manual checks use the same flow.

The helper verifies the [Ed25519](https://pkg.go.dev/crypto/ed25519) signature of the exact payload bytes with the public key embedded at build time. It checks the repository name, numeric version and platform entry. Only newer versions are downloaded. The release tag and archive name are derived locally. The payload supplies the expected size and SHA-256 digest. The installer checks the cached manifest and archive again before extraction.

The app asks before restarting. Keep the original application name and use a writable parent directory. After the app exits, the helper moves the old installation to a sibling folder named `.BlankSound-update-*/previous` and puts the new one in place. If the swap or launch command fails, it attempts to restore the previous installation. It cannot detect crashes after launch. To recover manually, close the app, move the current installation aside and restore `previous` under the original name. Keep personal files outside the installation directory.

## Publishing a stable version

1. Set a higher numeric version such as `0.2` or `0.1.1` in `update/version.txt`, `CFBundleShortVersionString` in `macos/Info.plist` and `displayVersion` in `desktop/app/package.json`. Increment `CFBundleVersion` and use three components for the Node package version. Update the guides, both README download links and release notes. Check the sizes in `screenshots/download-*.svg` against the final archives. If package names change, update the [download counter](../.github/scripts/readme_stats.py) too.
2. Run the tests and build all platforms from the same commit using the [build instructions](../README.md#build-from-source). The CI workflow produces test artifacts only. Review and test the actual release archives before signing.
3. Put the three final archives in a single directory. The macOS ZIP must contain `BlankSound.app` at the root. Both desktop archives must contain `BlankSound/`. Keep the existing private key in protected offline storage outside the checkout. Only [the public key](public.key) belongs in source control. Replacing it breaks the trust chain for installed copies.
4. Sign locally, test extraction and generate the checksums. Set `RELEASE_DIR` and `SIGNING_KEY` to absolute paths. On the release Mac, use the same filesystem for the archives and temporary directory.

```sh
set -eu
version=$(cat update/version.txt)
mac="BlankSound-$version-macos-arm64.zip"
win="BlankSound-$version-windows-x64.zip"
linux="BlankSound-$version-linux-x64.tar.gz"
ditto -c -k --norsrc --keepParent macos/Build/BlankSound.app "$RELEASE_DIR/$mac"
cp "desktop/dist/$win" "desktop/dist/$linux" "$RELEASE_DIR/"
node update/sign.cjs sign "$SIGNING_KEY" "$RELEASE_DIR"
(cd update && BLANKSOUND_RELEASE_DIR="$RELEASE_DIR" go test -count=1 -v ./... && go vet ./...)
(cd "$RELEASE_DIR" && shasum -a 256 "$linux" "$mac" "$win" BlankSound-updates.json > SHA256SUMS.txt)
```

5. Create a draft [GitHub release](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) for tag `v<version>` on the tested commit. Attach the three archives, `BlankSound-updates.json` and `SHA256SUMS.txt`. Compare uploaded sizes and digests before marking the release as latest. Never replace published packages under the same version.
6. Run `macos/Build/BlankSound.app/Contents/Helpers/BlankUpdate check` with the published build. Expect `current`. An older compatible build should report `ready <version>` after download. Test restart separately on each target OS.

The manifest signature authenticates the download within BlankSound. Operating system checks such as Apple notarization and Windows publisher signatures are separate.
