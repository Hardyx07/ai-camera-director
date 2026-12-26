# Native app, built on GitHub's Macs

The developer has an iPhone and a Windows laptop but no Mac, and Xcode only runs
on macOS. We build a native Swift app on GitHub Actions' macOS runners, unsigned,
and install it from Windows with Sideloadly and a free Apple ID. The repo is
public because macOS build minutes are then free and unlimited.

## Considered options

- **PWA**: no build step and instant refresh, but no exposure control, no Apple
  Vision, a camera prompt at every launch, and a share-sheet tap to save. We chose
  camera control over faster iteration.
- **Private repo**: about 190 macOS minutes a month. Still possible later.

## Consequences

- Nothing secret can go in the repo or the build. The Gemini key is typed into the
  app and kept in the Keychain, not in `Secrets.xcconfig`.
- There is no live debugger, so the app carries its own log screen.
- Each app change costs a build and a reinstall. Logic belongs in the guidance
  engine, which is testable on Windows, and thresholds are adjustable on the phone.
- The app expires after 7 days unless Sideloadly renews it.
