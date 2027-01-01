# Book art

Draws the 80 pictures of the book and the light positions that go with them, and writes both to `HermesMobile/Resources/BookArt`. Needs Google Chrome and macOS (`sips`).

```bash
scripts/book-art/export.sh             # add a folder to also keep the lossless PNGs
```

- `world.js` puts a scene together: cameras (`CAM`), seasons, colors, and how the ground looks by moonlight (`moonground`). It leaves her room to `walls.js` and `furniture.js`, and the mobile over the crib to the app (`BookMobile.swift`), where it stirs. `Q` is the pixels per point.
- `tree.js` draws the old tree. The main limbs are drawn by hand (`LIMBS`) and smaller branches grow from them without crossing. All of it becomes one body of wood, so forks blend; light, bark, limb snow, leaf masses (`CLUMPS`, with sky in the `GAPS`) and lantern spots (`hang`: 60 for single days, then the ones for months) follow from that body. Every season shares one tree; each leafy one has its own outline (`DIPS`) and its own gaps, never two alike on one level, which would look like eyes. Moving a limb, a gap or a dip moves lanterns that are already lit.
- `ground.js` draws the hills with their rolls or drifts, the path, grass, frost and flowers, the village, the pines, the light the windows throw on the grass, and what only `far` shows: a pond, a fence, a wall and shrubs. The app's footprints follow the path's middle (`PATH`, `BookTraces.swift`), so move both together.
- `nature.js` has the shared drawing helpers and the house.
- `solids.js` paints a solid the way everything in her room is painted: soft steps of three colors, a shadow side, the dark where things meet, and a shadow on the floor. The light is the window's by day and the lamp's by night.
- `walls.js` paints her room around the furniture the same way: paper, window and sill, curtains, floor and rug.
- `dusting.js` paints the light snow that lies on a green season, as one see-through layer a scene (`wide`, `tree`, `yard`, `far`) that fits over every land.
- `furniture.js` models the room's furniture as such solids: the crib, its bedding and cloth, the lamp, the bookcase and the box for older keepsakes. At night the lamp reaches less of what is far from it (`LAMP`). Nothing in the bed may look like someone lying there. It also says where a keepsake can stand (`PLACES`).
- `keepsakes.js` models the six keepsakes, also as solids. Each is painted as it looks beside the lamp, and the app dims it by where it stands. `SECOND` holds the other color each has when it comes to stand beside its twin (`BookRoom.isSecond`).
- `export.html` asks them for one picture, or for the positions. `export.sh` runs it for each one and converts to HEIC.

`ONLY="room-day keepsake-star-day" scripts/book-art/export.sh` makes just those, and the positions. Four pictures are drawn at once; `JOBS=2` makes it two.

## Pictures

`<scene>-<land>-<day|night>.heic` and `room-<day|night>.heic`, each 390 x 560 pt at 3x (1170 x 1680 px). `BookArt.size` is that point size.

- Scenes keep the prototype's cameras (`CAM` in `world.js`): `wide`, `tree`, `door`, and `yard`, which is `wide` without the house and path. `far` stands further back than `wide`, with open land to the left of the tree (`leftward`), for a page with little room for its picture. `foreground` paints two more rises down to its foot, where the path runs on.
- The sky is transparent, and so is the window in the room. The app draws the sky, sun, moon, stars, clouds, rain, snow, lanterns, footprints, shoes, the mobile over the crib and the glow around lit windows.
- `dusting-<wide|tree|yard|far>.heic` lie over the land and under the footprints while it snows on a land that has none.
- `keepsake-<star|book|flower|globe|heart|moon>-<day|night>.heic`, and the same with a `2` after the name for the second color, are 120 pt squares at 3x with their own contact shadow. They stand on `keepsakeFoot` of their height, at half size in the room.
- Night is its own painting in moonlit colors, with the window panes already lit. Draw night at full strength and day over it at the hour's opacity.

## Positions

`lanterns.json` holds, for each scene, its camera (`origin` and `zoom` over `wide`) and, in the scene's own points, the lantern spots in lighting order, which of them hang clear of the leaves (`clear`), the window panes and the glows; and for the room, the window, where the yard goes behind it, the lamp and how far its light carries, the foot of each place a keepsake can stand (in the order they fill) and the box. `BookArt.swift` documents each one. The lantern order depends on Chrome's sort, so check that existing lanterns stayed put after exporting with a new Chrome.
