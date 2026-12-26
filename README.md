# AI Camera Director

A personal iPhone app that suggests shots for a scene, guides people into them with
one short line at a time, then takes the photo.

**Status:** milestone 1, a camera with 0.5x and 1x zoom, a shutter, and saving to
Photos. The plan is in [docs/spec.md](docs/spec.md).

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

## When something goes wrong

Tap **Build N** in the app to open the log, then share it. The number shows which
build is installed.
