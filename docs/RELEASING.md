# Releasing

`make release` publishes the version in `Sources/AMCPCore/Version.swift` as a GitHub release and a cask in [schovi/homebrew-tap](https://github.com/schovi/homebrew-tap). A push to the tap reaches every user.

It runs on the Mac that holds the Developer ID key, not in GitHub Actions, so the key never leaves that Mac.

## Release a version

1. Set the version in `Sources/AMCPCore/Version.swift`.
2. Run `make test`. It refreshes `docs/tools.yaml`.
3. Commit both files and push them to `main`.
4. Run `make release`. It unlocks the signing keychain first.

| Step | What happens | Public |
|---|---|---|
| Check | Clean tree at `origin/main`, new tag, Developer ID certificate, `notarytool` profile, `gh` login | No |
| Build | Tests, release build, signature with hardened runtime and timestamp | No |
| Notarize | Apple checks the app. The script staples the ticket and asks Gatekeeper | No |
| Release | Tag `v<version>` and `AMCP-<version>.zip` on GitHub | **Yes** |
| Tap | `Casks/amcp.rb` with the checksum of the file that GitHub serves | **Yes** |

- A failure before Release publishes nothing. Fix it and run `make release` again.
- If only the tap step failed, run `make release-tap`.
- Never replace the file of a published version. Release a new version instead.
- `NOTARY_PROFILE` and `NOTARY_KEYCHAIN` override the defaults `notary` and `signing.keychain-db`.

## Unlock the signing keychain from 1Password

`make unlock`, `make reinstall`, `make package` and `make release` read the password of the keychain with the 1Password CLI when the keychain is locked. Tell each checkout once where it is:

```sh
git config amcp.opReference "op://<vault>/<item>/password"
git config amcp.opAccount "<account id>"   # only with several accounts
```

This stays in the local git config, because the repo is public. Without it, unlock by hand: `security unlock-keychain ~/Library/Keychains/signing.keychain-db`.

## Try it without publishing

`make package` writes the signed app, the zip and the cask to `.build/package`. It needs no Developer ID. Without one, Gatekeeper refuses the app on other Macs.

## First release

**Before:** run `make reinstall` on the Mac with the Developer ID key. It signs with the same runtime and entitlements as a release. Then request access for Reminders, Calendar, Contacts and Control of Messages. Each dialog must appear, and AMCP must report the access.

**After:** add `brew install --cask schovi/tap/amcp` to the README, `brew uninstall --zap --cask amcp` to [SETUP.md](SETUP.md), and AMCP to the table in the tap's README.

**With the second release:** check that `brew upgrade --cask amcp` keeps the permissions and restarts the service.

## Limits

Apple silicon only.
