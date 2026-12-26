# Changelog

## 1.4.0

- **Keep awake while agents work.** The Mac stays on while Hermes, Claude Code, Codex or Antigravity is at work on it, and may
  sleep again once they are done. The screen can go off meanwhile. Off until you turn it on.
- **Non-stop** goes on with the lid closed. The screen goes dark at the angle you pick while you close the lid, and comes back
  when you open it. Ends at 10% battery or when macOS reports that the Mac is too hot, and lid sleep is back right away if
  Corbel quits or crashes. This one is new: try it once with the lid closed before you leave something important running.
- Keep awake and Non-stop have buttons in the top row of the island, on every tab.
- New **Keep awake** page in the settings, with the lid drawn the way it is right now. Drag the handle to set the angle.

## 1.3.0

- New **Battery** page in the settings: health, charge cycles and temperature at a glance.
- **Stop charging at** 80 to 100%. This sets the limit macOS has itself, so it also holds while the Mac sleeps or Corbel is
  closed. It appears where macOS offers such a limit.
- **Don't charge while hot** pauses charging when the battery gets warm (33, 35 or 38°) and goes on once it is 3° cooler. The
  Mac keeps running from the adapter meanwhile. An almost empty battery is always charged. Needs macOS 27 and your password
  once, because only a helper that runs as root can stop charging. Off until you turn it on, and removable in the settings.
- A note beside the camera when charging pauses, and when the battery passes 42° while plugged in.

## 1.2.4

- The trackpad taps once when the pointer reaches the notch. With the pointer resting just below it, the island could open
  and close by itself and tap again and again.

## 1.2.3

- The pointer no longer jitters when you push it against the camera with the island open; it stays on one line.

## 1.2.2

- The pointer moves freely around the notch. Sliding along the edge of the camera with the island open used to stop it
  for a quarter of a second at a time.

## 1.2.1

- Pictures in the clipboard history take up 64 MB together at most. The oldest ones make room; pinned ones and the one
  just copied always stay.
- The preview in the settings no longer draws its sample pictures again every time, which cuts the memory it needs by
  more than half.

## 1.2.0

- The island opens and closes as one shape. Before, the closed and the open island faded into each other halfway.
- The pointer no longer disappears behind the camera while the island is open; it comes out just below.
- Cards are buttons all over: focus timer, keep awake, eye breaks and the next event react wherever you click, and grow a
  little under the pointer.
- Picking something from the clipboard history says "Copied" right on the card.
- New settings with a live preview of the island, a page for each feature and far less to read.

## 1.1.0

- Convert files: drag them to the island and drop them on a format, or use Convert on the shelf. The result is saved next to
  the original, which stays as it is. Conversion is done on your Mac by [Filee](https://github.com/KnifeLemon/Filee), which
  Corbel uses if it is installed and otherwise downloads when you ask for it.
- Copying text from an image can no longer get stuck while the Mac is busy.

## 1.0.1

- The music helper no longer stays behind when Corbel is killed or crashes.

## 1.0.0

First release.

- Now Playing from any app, with cover, seek bar and controls.
- A shelf for files, text, links and images: drag in, drag out, AirDrop, zip, shrink images, copy text from an image.
- Clipboard history with search and pins, kept in memory only.
- Focus timer, keep awake and eye breaks.
- Volume, brightness, battery and audio output beside the camera.
- Optional next calendar event with a Join button, and optional weather.
- Works on displays without a notch too.
