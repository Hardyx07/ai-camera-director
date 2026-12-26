# AI Camera Director

An iPhone app that suggests shots for a scene and guides people into them with one
short line at a time.

## People

**Holder**:
The person holding the phone and taking the photo.
_Avoid_: User, photographer

**Subject**:
The one person the shot is about. On the front camera, the holder is the subject.
_Avoid_: Model, target, person

## Planning a shot

**Scan**:
The single wide picture of the scene that shot plans are chosen from.
_Avoid_: Capture, snapshot

**Shot plan**:
A description of one photo worth taking: its framing, where the subject stands, and
their pose.
_Avoid_: Suggestion, shot idea

**Built-in shot**:
A shot plan that ships with the app and does not depend on a scan.
_Avoid_: Default, fallback shot

**Card**:
A shot plan as shown to the holder to choose from.
_Avoid_: Preview, thumbnail

**Frame box**:
The part of the scan that becomes the photo.
_Avoid_: Crop

**Subject box**:
The subject's place inside the final photo.
_Avoid_: Person box, bounding box

**Pose**:
A named body position, including the direction of the face. A pose and its mirror
image are the same pose.
_Avoid_: Template, stance

## Guiding

**Aim**:
Turning the phone so it points at the frame box.
_Avoid_: Pan, framing

**Phone pitch**:
How far the phone is tilted up or down from level.
_Avoid_: Angle

**Observation**:
What the phone can sense at one moment: its rotation and the subject's body and face.
_Avoid_: Reading, frame

**Instruction**:
The one line shown at a given moment.
_Avoid_: Hint, tip, prompt

**Subject cue**:
An instruction the holder passes on to the subject. It starts with "Tell them:".
_Avoid_: Command
