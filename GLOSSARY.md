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

**Photo kind**:
What the holder wants a photo of: a person, the scenery, or a selfie.
_Avoid_: Mode, category

**Wish**:
What the holder asks for in their own words, before a scan or about the cards.
_Avoid_: Prompt, message, query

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

**Action**:
What people do in a shot that the app cannot check, such as leaning on a railing.
_Avoid_: Tip, direction

**Frame box**:
The part of the scan that becomes the photo.
_Avoid_: Crop

**Subject box**:
The subject's place inside the final photo. In a selfie, the place of their head.
_Avoid_: Person box, bounding box

**Pose**:
A named body position, including the direction of the face. A pose and its mirror
image are the same pose.
_Avoid_: Template, stance

**Finished photo**:
A second copy of the photo with the shot plan's blur and colour. The first is the original.
_Avoid_: Edit, filter, result

## Guiding

**Aim**:
Turning the phone so it points at the frame box.
_Avoid_: Pan, framing

**Phone pitch**:
How far the phone is tilted up or down from level.
_Avoid_: Angle

**Reading**:
What the phone senses at one moment: how it is turned and tilted, and the figures in view.
_Avoid_: Observation, frame

**Figure**:
One person as the phone sees them: the area they fill and where their joints are. Never
a picture of them.
_Avoid_: Body, skeleton

**Instruction**:
The one line shown at a given moment.
_Avoid_: Hint, tip, prompt

**Subject cue**:
An instruction the holder passes on to the subject. It starts with "Tell them:".
_Avoid_: Command
