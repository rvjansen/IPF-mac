# Optional Developer ID signing for macOS

The default ZIPs use ad hoc signing. Each optional signing job uses
a fresh GitHub-hosted Mac to sign the tested app and four command-line
tools with hardened runtime and secure timestamps. It submits the ZIP to
Apple, waits for acceptance, staples the app, checks Gatekeeper and creates
`crxview-macos-arm64-signed.zip` or `crxview-macos-x86_64-signed.zip`.
The two jobs run independently, each using its own architecture’s tested ZIP.
ZIP files themselves cannot be stapled.
The job uploads an Actions artifact. It does not publish a release.

## One-time setup

1. Create a GitHub environment named `macos-signing`. Restrict it to
   protected release tags matching `v*`. Restrict tag creation to trusted
   maintainers and require review of the workflow and signing script before
   approving a deployment. Anyone who can modify code running with those
   secrets could use the signing identity.
2. On the Mac that owns the Developer ID Application identity, use Keychain
   Access to export that certificate and its private key as a password-protected
   PKCS#12 file. Use a dedicated release identity if preferred. An Apple
   Development certificate for iPad deployment cannot substitute for it.
3. Create an App Store Connect team API key with access to notarization.
   Add these five **environment secrets** to GitHub. For each file, use
   `base64 -i FILE | pbcopy` on macOS, paste the result into the secret field
   and clear the clipboard afterwards. Keep private keys out of Git and logs.

| Secret | Value |
|---|---|
| `DEVELOPER_ID_P12` | Base64 of the password-protected .p12 file |
| `DEVELOPER_ID_PASSWORD` | Password for the .p12 file |
| `ASC_KEY_P8` | Base64 of the API key .p8 file |
| `ASC_KEY_ID` | API key ID |
| `ASC_ISSUER_ID` | Team API issuer UUID |

4. Set the **repository variable** `MACOS_SIGN_RELEASES` to `true`.
   Push a reviewed version tag and approve the environment deployment.
   Only tag pushes run this job. Pull requests, branch pushes and manual
   test builds continue to work without signing credentials.

If signing or notarization fails, the signed artifact is withheld. Inspect
the Actions log for the submission ID and use `xcrun notarytool log` with
your own credentials for details. The ordinary ad hoc build remains available.

See [GitHub's certificate guidance](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)
and [Apple's notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
