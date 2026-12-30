# Book art

Draws the 54 pictures of the book and the light positions that go with them, and writes both to `HermesMobile/Resources/BookArt`. Needs Google Chrome and macOS (`sips`).

```bash
scripts/book-art/export.sh             # add a folder to also keep the lossless PNGs
```

- `world.js` and `nature.js` are the approved prototype's drawing code. `nature.js` differs in two places: siding continues behind the gable trim so no sky shows through the wall, and the eave's shadow stops at the wall. `world.js` differs only in `Q`, the pixels per point.
- `furniture.js` adds what the prototype's room lacked: a bookcase and the box for older keepsakes. It also says where a keepsake can stand (`PLACES`).
- `keepsakes.js` models the six keepsakes as solids and paints them from the light in the room: the window's by day, the lamp's by night.
- `export.html` asks them for one picture, or for the positions. `export.sh` runs it for each one and converts to HEIC.

`ONLY="room-day keepsake-star-day" scripts/book-art/export.sh` makes just those, and the positions.

## Pictures

`<scene>-<land>-<day|night>.heic` and `room-<day|night>.heic`, each 390 x 560 pt at 3x (1170 x 1680 px). `BookArt.size` is that point size.

- Scenes keep the prototype's cameras (`CAM` in `world.js`): `wide`, `tree`, `door`, and `yard`, which is `wide` without the house and path.
- The sky is transparent, and so is the window in the room. The app draws the sky, sun, moon, stars, clouds, rain, snow, lanterns, footprints, shoes and the glow around lit windows.
- `keepsake-<star|book|flower|globe|heart|moon>-<day|night>.heic` are 120 pt squares at 3x with their own contact shadow. They stand on `keepsakeFoot` of their height, at half size in the room.
- Night is its own painting in moonlit colors, with the window panes already lit. Draw night at full strength and day over it at the hour's opacity.

## Positions

`lanterns.json` holds, for each scene, its camera (`origin` and `zoom` over `wide`) and, in the scene's own points, the lantern spots in lighting order, the window panes and the glows; and for the room, the window, where the yard goes behind it, the lamp, the foot of each place a keepsake can stand (in the order they fill) and the box. `BookArt.swift` documents each one. The lantern order depends on Chrome's sort, so check that existing lanterns stayed put after exporting with a new Chrome.
