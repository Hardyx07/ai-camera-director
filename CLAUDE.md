# AI Camera Director

Personal iPhone app in Swift. Read `docs/spec.md` before changing behaviour, and use
the words in `GLOSSARY.md` for names in code and text.

- **One milestone at a time.** Stop after each one for a test on the real iPhone.
- **This repo is public.** Never commit or log an API key, a photo of a person, or
  personal details.
- **There is no Mac.** Pushing app changes builds them on GitHub
  (`.github/workflows/build.yml`); that build is the only compile check for the app.
- Xcode picks up new files in `CameraDirector/` automatically. Edit
  `CameraDirector.xcodeproj/project.pbxproj` only for build settings and packages.
- Report failures through `AppLog`. The log screen is the only way to see what went
  wrong on the phone.
