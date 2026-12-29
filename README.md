# AI Camera Director

A personal iPhone app that suggests shots for a scene, guides people into them with
one short line at a time, then takes the photo.

**Status:** patch 4 of 5. Choose a person, the scenery or a selfie, and say what you want in
your own words. The app suggests shots with Gemini, sets the camera for each one, guides
people into it, then takes the photo by itself. Without a key or internet it offers
built-in shots. The plan is in [docs/spec.md](docs/spec.md).

## Install on an iPhone from Windows

**Once**

1. Install iTunes from Apple's website, not the Microsoft Store.
2. Install [Sideloadly](https://sideloadly.io).

**Every new build**

1. Open the newest green run under **Actions**, and download the `.ipa` file at the
   bottom of its page. You must be signed in to GitHub.
2. Connect the iPhone by cable, and tap **Trust** if it asks.
3. Drag the `.ipa` into Sideloadly, enter an Apple ID, and press **Start**.

**On the iPhone, the first time**

1. Settings > General > VPN & Device Management: trust your Apple ID.
2. Settings > Privacy & Security > Developer Mode: turn it on and restart.

The app stops opening after 7 days. Install it again, or let Sideloadly renew it.

## Add a Gemini key

1. Create a free key in [Google AI Studio](https://aistudio.google.com/apikey).
2. In the app, tap **Build N > Gemini**, paste it and save. You can also choose the model there.

The key is stored only in the iPhone's Keychain. Each request sends Google one picture with
the faces blurred, and what you asked for. **Build N > What Gemini saw** shows the last one.

## When something goes wrong

Tap **Build N** in the app, open **Log**, then share it. The number shows which build is
installed. **Share last guided shot** sends what the app saw, as joint positions only.
