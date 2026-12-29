# AI Camera Director

Personal iPhone app in Swift. Read `docs/spec.md` before changing behaviour, and use
the words in `GLOSSARY.md` for names in code and text.

- **One patch at a time** (see Milestones in the spec). Stop after each one for a test on
  the real iPhone.
- **This repo is public.** Never commit or log an API key, a photo of a person, or
  personal details.
- **There is no Mac or local Swift.** Pushing runs the engine's tests and builds the app on
  GitHub (`.github/workflows/build.yml`). That is the only compile check.
- Before giving the user a build, run `gh workflow run build.yml --ref <branch>` and look at
  the `launch.png`, `Cards.png` and `Result.png` it uploads. They show launch crashes and layout mistakes.
- Guidance rules belong in `GuidanceEngine/`, with a test. Thresholds belong in
  `shared/rules.json` and wording in `shared/instructions.json`.
- Avoid type names Apple uses. Clashes in the engine package cannot be worked around,
  because its main type has the same name as the module.
- Xcode picks up new files in `CameraDirector/` automatically. Edit
  `CameraDirector.xcodeproj/project.pbxproj` only for build settings and packages.
- Report failures through `AppLog`. The log screen is the only way to see what went
  wrong on the phone.
