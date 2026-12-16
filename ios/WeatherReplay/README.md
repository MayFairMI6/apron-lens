# AirfieldLens live camera replay

This native iPhone companion locates `Resources/WeatherApron.png` as a real ARKit image anchor. Print the [supplied diagram](Printable%20Airport%20Diagram.pdf) at **24 × 16 cm**, without scaling or cropping. Camera-space target positions and taps use that anchor's current transform. Tracking loss or an out-of-view target removes its annotation and rejects new target taps; point the camera back and select the target again.

The app works offline after installation. It opens the exported `WeatherReplay.json` and exposes the received report prefix at the selected source time. The queue comparison is the exact bundled forecast at **465 seconds**, not a continuously recomputed or live operational forecast. The bundled dialogue runs on local rules. Notes begin empty, stay private in the current app session, and are attributed to the user rather than a report. Reopening a note revisits its saved source time. Backward seeking clears the dialogue thread and hides future notes. Camera images are not written or transmitted.

Use the Fog or Snow selector, then the source-time shortcuts. Locate and tap the runway or lane, write a note, and use **Ask about note** or enter a follow-up question. Examples include “Is it cleared?” (clarification), “Has the restriction lifted?”, “Tell me when the movement is released”, and, at 465 seconds, “Would one extra chance to use the runway help?” Treatment, inspection, de-icing, readiness and movement release remain distinct.

The source diagram covers x = −1000…1000 m and z = −650…683.333333 m of the fictional airfield. Its west-lane selection is an authored subarea of existing pavement. Image-top corresponds to local −Z in ARKit; the Unity/source north axis is therefore reversed in the image-plane mapping. See the [placement record](../../experiments/weather_print_checks/geometry.json) for the map coordinates. Thin projected outlines and small labels are presentation, not evidence of a real airport condition.

Build the existing `WeatherReplay.xcodeproj` in Xcode, or regenerate it from `project.yml` with the locally installed XcodeGen. A generic unsigned compilation can be checked with:

```
xcodebuild -project WeatherReplay.xcodeproj -scheme WeatherReplay \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

An unsigned `.app` is not installable on an iPhone. For a device run, connect the iPhone, select it in Xcode, choose an already available signing team, and run the WeatherReplay scheme. Any Apple account or device confirmation stays in Xcode; no credentials belong in this project. There is no server or network setup step. In iPhone Simulator, the camera area displays six views of the same diagram embedded in the printable PDF. Swipe left across the image to go from front to tilted, closer, partly covered, away and back to the page. Swipe right to go back. Each view uses a placement estimated from the saved image pixels before the app was built. The app uses that placement to draw the outlines and interpret taps. The simulated camera and the bundled weather replay work without the external driver.

To rehearse the interaction, select Fog and 625 seconds, tap Runway 09 and save a short note. Move to the tilted and partly covered views. The note should stay associated with the runway. On the table-only view the targets should disappear. When the diagram comes back, tap the runway again to read the saved note. On an iPhone the camera follows the real print continuously using ARKit. The six Simulator views exercise the interaction at fixed viewpoints. Physical acquisition, lag, lighting changes and motion blur require a device check.

Run `swift test` from this directory for the host-independent received-prefix, topic, notification, note, forecast and diagram-mapping checks. Physical acceptance still requires a paired iPhone: acquire the print, rotate and translate the phone, select both target areas, move the target out of view, verify that annotations disappear and taps stop, then reacquire and reopen the same note. Test portrait and landscape. An unsigned build or simulator screenshot does not replace these checks.

## Pointing at the printed map

Use **Fog** for the two-target handoff. **Runway 09** is the broad dark strip. **Parallel taxiway** is the narrower straight pavement above it, before the curved ends. In **Snow**, the selectable surface remains West apron lane. Notes stay in the same app session.

1. Print the existing diagram at actual size, with the diagram itself measuring 24 × 16 cm. Open the Xcode project, select the WeatherReplay scheme and the connected iPhone, select your signing team, and run. Allow camera access.
2. Hold a single index finger close to the middle of one printed surface with the other fingers folded. Keep the page and finger visible. The app looks for a stable target for at least 0.35 seconds. While the proposed surface name is visible, use your other hand or have the phone holder tap **Confirm**. You can also tap the surface or its label directly.
3. Save an observation on the taxiway. Select the runway and verify the taxiway note disappears. Briefly move the print out of view, then bring it back, select the taxiway and reopen the note. Selecting a location cannot create a report or authorize an aircraft.
4. To rehearse in Simulator, **press and hold the pavement in the camera image** to place a stationary virtual fingertip. Pressing elsewhere repositions it. Tap **Confirm** when the name appears. A short tap selects directly. Swipe on the image to change camera views; each new view needs a fresh point. Virtual fingertip input exercises the selection path independently of real hand recognition.

The device detector runs Apple Vision locally on the ARKit camera frame and projects the fingertip onto the tracked page. This is a near-paper pointing interaction; holding a finger high above the print can shift the inferred location. An ambiguous point, open palm or unstable tracking should leave selection to the reviewer. If the narrow taxiway is difficult to target, frame the sheet more closely or use a tap. Verify both surfaces, an off-pavement point, tracking loss and return in the actual lighting before presenting.
