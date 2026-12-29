# AI Camera Director: spec

Agreed on 2026-12-26. Terms in **bold** are defined in [GLOSSARY.md](../GLOSSARY.md).

## Goal

A personal iPhone app, not for the App Store. It suggests 3 shots for a scene,
guides people with one short text line, then takes the photo. Zero running cost.

## Rules

- Swift, SwiftUI, AVFoundation, Vision, CoreMotion
- No third-party packages, server, login, voice or ARKit
- iOS 17+, portrait only. Test device: iPhone 14 on iOS 27.2.1 (0.5x and 1x lenses)
- One instruction at a time, max 4 words (excluding "Tell them:")
- The manual shutter always works
- No Mac: GitHub Actions builds the app. See [ADR 0001](adr/0001-native-app-built-in-the-cloud.md)

## Flow

Camera -> choose a **photo kind** -> Scan -> up to 3 cards -> Guide -> Auto-capture -> Result

- Photo kinds are Person, Scenery and Selfie. Without them Gemini had to guess whether
  someone should be in the photo. Selfie uses the front camera, the others the back one.
- The holder can type a **wish** before a scan, and more wishes on the cards screen. Each one
  asks Gemini again about the same scan, together with the earlier wishes and the shots on
  screen. Gemini also answers in a sentence or two.

## Scan

- The back camera scans at 0.5x if available, so there is room to choose a
  crop. Otherwise 1x.
- Blur every detected face on the phone before upload. Free-tier content can be
  used by Google to improve its products, and Gemini only needs body positions.
  Faces are found by face detection and by body joints, because each misses some.
  If that step fails, nothing is uploaded. The debug screen shows the last upload.
- Google is asked not to store the request (`store: false`). The names of recorded
  poses are sent with it, so they should not be people's names.
- Resize to about 1024px JPEG.
- A slow model must not use up the whole scan. When a model has not answered after 9s, the
  next one is asked as well, and the first good answer wins. After a refusal or an unusable
  answer the next one is asked at once. The cards show which model answered, and how fast.
- Models in config, default `gemini-3.6-flash` with low thinking. The first version used
  `gemini-3.5-flash-lite` with almost none, and its ideas were safe and ordinary. The
  Gemini screen can switch models, to compare them without a new build.
- Use structured JSON output. The schema lists fields in the order the model should
  think: the scene and its light first, then why a shot is good, then its boxes.
- `prompt.md` holds what every scan needs, and `prompt-<kind>.md` what differs per photo kind.
- Wishes are sent to Google but never logged, because the log gets shared.
- The API key is typed into the app once and stored in the Keychain. It is never
  in the repo, the build, or a log.
- On timeout (45s for the whole scan), quota error, no key or no internet: say why, offer
  "Try again" with the same scan, and show built-in shots. They use a centred frame and skip
  Aim, because they cannot know the scene. Scenery has none for the same reason. When a wish
  fails, the cards already there stay.
- Aim works until the app goes to the background, where turning is not followed. The
  cards then close, and a new scan is needed.

## Shot plan (JSON)

- `title` (max 4 words) and `why` (max 12 words), both shown on the card
- `action` (max 16 words): what people do that the app cannot check. Shown on the card, and
  above the photo while guiding. In scenery it is for the holder.
- `frameBox`: crop of the scan that becomes the photo
- `subjectBox`: the subject's place inside the final photo, or null
- `poseId`: must exist in `poses.json`, or null. Requires a `subjectBox`.
- `phonePitch` (degrees), used only when there is a `subjectBox`
- `exposureBias` (-1 to 1)
- `warmth` (-1 to 1): colour, added to the finished photo
- `freezesMotion`: limits the exposure to 1/250s
- `blursBackground`: only when the photo cuts the subject off, because a blurred floor
  looks wrong around feet
- `lightSide`: the side soft light comes from, or null. Requires a `subjectBox`.

Boxes are `[ymin, xmin, ymax, xmax]`, 0-1000. Validate everything.

`frameBox` must have the photo's shape. The scan has that same shape, so its
height and width spans must be equal. The app sets the zoom from that span; the
holder never has to. The smallest span is 400, which is 1.25x on the iPhone 14.

Small mistakes are repaired: a frame gets the photo's shape, and tilt, exposure and
titles are cut to their limits. A plan with an unusable box is dropped. A pose that
would reach outside the photo is dropped from its plan. The photo kind is enforced: scenery
never has a subject, and the other kinds always do.

In a selfie, `subjectBox` covers only the head, 230 to 420 tall, which is what fits at arm's
length. A body cut off at the chest has no reliable size, but a head does. `frameBox` is
always the whole scan, because the holder turns together with the phone.

Cards show the cropped scan with the pose outline drawn on top. Never generate
images.

## Guidance engine

Pure Swift module with no camera code and no Apple-only frameworks, so its tests
run on any machine. Input: readings and a shot plan. Output: one instruction. No AI
calls here.

Check in this order:

1. **Aim**: CoreMotion rotation since the scan vs the `frameBox` centre
2. Distance: the subject's height vs `subjectBox`, or width when the photo's edge
   cuts either one off
3. Position: the subject's centre vs `subjectBox`
4. Phone height: pitch plus the subject's vertical position
5. Pose: joint angles vs the template
6. Face direction: vs the pose's face, worked out from its nose and ears
7. Light: with a `lightSide` and no `poseId`, the face turned about 25 degrees that way
8. "Hold still"

**Only one check controls tilt.** With a `subjectBox`, `phonePitch` sets the tilt
in check 4 and Aim checks only the sideways turn. Without one, Aim controls both
and `phonePitch` is ignored. Otherwise the two could contradict each other
forever.

- No `subjectBox`: skip 2-7.
- `subjectBox` but nobody visible: "Tell them: step in".
- No `poseId`: skip 5 and 6. With one, skip 7, because the pose sets the face.
- Several people visible: guide only the one who best matches `subjectBox`.
- Pose: accept the template or its mirror image, whichever is closer.

Avoid flicker: a change must last 0.4s, each line shows at least 1s, and enter
and exit tolerances are separate. After 20s, relax the tolerances. All thresholds
live in `rules.json`, and the debug screen can change them without a new build.

## Who gets the text

- Back camera: phone moves address the **holder** ("Step back"). Subject cues
  start with "Tell them:".
- Moving the subject: use arrows, never left/right.
- Moving a limb: never say left/right. Highlight the limb on screen.
- Front camera: address the holder, with their own words in `instructions-selfie.json`. The
  preview, the scan and all places are mirrored. The saved photo is not, like Apple's camera.

## Capture

- Photo preset, quality prioritised
- When all checks pass for 0.6s, take 3 photos. Pick the best by sharpness and
  Vision face quality. Save to Photos.
- While guiding, focus and light metering follow the subject's head.
- Blur and colour go on a second copy, the **finished photo**. The original is always
  saved first. The blur uses Vision's person cut-out: Apple's depth capture locks the
  zoom. Colour is added afterwards, because the combined 0.5x and 1x camera is not
  expected to accept manual colour settings.

## Shared files (Android will reuse these)

`shared/`: `prompt.md`, `prompt-<kind>.md`, `shot.schema.json`, `gemini.json`, `wishes.json`,
`builtin-shots.json`, `poses.json`, `instructions.json`, `instructions-selfie.json`,
`rules.json`, `fixtures/`

## Milestones

0. Prove the route: preview and shutter, built by GitHub, opened on the iPhone.
   Done 2026-12-26.
1. Camera, zoom, manual shutter, save to Photos
2. Guidance engine with one hardcoded shot and one made-up pose, plus unit tests
3. Debug screen: photograph a real pose, extract joints with Vision, save to
   `poses.json`. Collect 12 poses.
4. Gemini scan, cards, offline fallback
5. Auto-capture and result screen
6. Front camera
7. Reference photo: extract its pose and framing on the device

Built in five patches, each followed by a real-device test:

1. Works offline: milestones 2, 3 and 5
2. Gemini: milestone 4, using the poses recorded with patch 1
3. Better photos: camera settings per shot, finished photos, light, stronger ideas. Added
   after patch 2 worked but its photos were only OK.
4. Ask and selfie: photo kinds, wishes, faster scans, and milestone 6. Added after scans timed
   out, Gemini put people in photos meant to be scenery, and testing alone was impossible.
5. Milestone 7

The simulator has no real camera. Instead of replaying video, the debug screen
shares the readings from the last guided shot. Saved in `shared/fixtures/`, they
replay through the engine in tests, with no pictures of anyone.

## Settle by testing

- Free Gemini scans per day: check in AI Studio before milestone 4. Google does
  not publish the number for this model.
- Aim after the holder walks: CoreMotion measures turning, not walking, so the
  framing drifts for nearby backgrounds. Judge in milestone 2 if it matters.

## Not now

Android, group shots, tripod mode, video, filters, editing by hand, accounts
