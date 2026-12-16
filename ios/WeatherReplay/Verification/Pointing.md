# Pointing on the printed diagram

Fog supports Runway 09 and the straight part of the parallel taxiway. Both can have distinct notes for the same flight and source time. A proposal must remain on one surface with index-tip confidence of at least 0.80 for at least 0.35 seconds, spanning at least three samples with gaps no longer than 0.20 seconds. The user confirms the named surface. Direct screen taps remain available.

| Check | Outcome |
|---|---|
| Core logic | 13 tests passed. Covered distinct notes on the two surfaces, target changes, loss and reacquisition, confidence and stale observations, report time and authority. |
| App in iPhone 18 Pro Simulator, iOS 27.0 | Two UI tests passed with a virtually positioned fingertip. They confirmed the named proposal, saved a taxiway note, used tap selection on the runway, recovered the note after leaving and reacquiring the diagram, rejected the gap, allowed tap to override a proposal, and cleared a pending proposal on rotation. |
| Recognition from actual pixels on macOS | The same Vision code accepted a pointing photograph, rejected an open palm and found no hand on the map-only control. Main photo composites hit the runway and taxiway in both tested orientations. One additional centered taxiway placement narrowly missed the pavement boundary upright; smaller hand images went undetected. The observations come from one pointing photograph. |
| Recognition from actual pixels in iPhone Simulator | The identical fixture probe returned zero hand observations, including on the pointing photograph. The recognition-positive checks failed. The successful UI tests supplied fingertip positions separately. |
| Physical iPhone | The app compiled for the iPhone device target without signing. Camera recognition, stable confirmation, physical map acquisition, and a full handoff remain to be tested on hardware. |

The printable PDF and the bundled map image have matching pixels. The second selectable polygon lies inside the straight printed taxiway surface before the curved ends. The selection never creates an airport report or provides movement authority. The capture in this folder is an actual Simulator screenshot. The two plain-text Vision results record the positive and negative outcomes.

For the first phone trial, have one person hold the phone while the other points near the print. Try both surfaces and the gap, briefly hide and restore the map, and test direct tapping. Record which location was intended, which was proposed, whether the note was recovered, and whether the phone kept recognizing the diagram when the hand entered view.
