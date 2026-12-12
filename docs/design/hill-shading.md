# Hill shading (IOS-165)

**Status:** agreed and built 2026-12-12 (the choices below answered that day; "As built" at the end). Builds on IOS-163 (`courses.md` part 9; GeoMapKit question 73).

## Need

The athlete wants to see the shape of the land on the map: where a course climbs, which side of a valley a path runs
on. The heights are already there: since IOS-163 every map block has a height grid (Copernicus DEM GLO-30, about 30 m),
made by the Mac and fetched by the iPhone with the block. Hill shading draws them as light and shade under the roads and
names.

## Design

1. **GeoMapKit: a source of heights for the map.** A protocol in `Elevation`, `HeightSource`, with `height(at:)` and the
   areas it covers; `HeightGrids` conforms. `MapView` and the renderer take an optional source; without one, nothing
   changes (the Watch, other apps).
2. **GeoMapKit: the shade.** When a frame is drawn (off the main thread, `MapFrameRenderer`), the shade of the frame's
   area is worked out at about one sample per two screen points: the slope and its direction from the heights round each
   sample (Horn's method, as GDAL does it), lit from the north-west, 45° above the horizon, the usual choice. It is drawn
   as one image over the land fills (multiply: dark on slopes away from the light, nothing on flat land) and under water,
   roads, paths and names, so these stay crisp. Part of the cached frame, so panning and zooming cost nothing more; only a
   new frame works it out again (an estimated few milliseconds on a Mac for a phone-sized frame; to be measured).
3. **GeoMapKit: the style.** `MapStyle.hillShade` (`HillShadeStyle`): strength, the zooms it shows at, its layer, the light.
   The standard style has it from zoom 9 to 17, fading in from 9 and out above 16, where 30 m cells would look blocky;
   the dark (night) style has it weaker and in a dark tone; the Watch style has none. Where no grid covers a place (the
   world overview, a block whose heights aren't here yet) there is no shade, with a soft edge.
4. **The app.** The maps get the heights of `Maps/Heights` (`HeightFiles` as a `HeightSource`, reading a block's grid
   when it comes into view and keeping a few): the Map tab, the route and course maps, the drawing, and the Mac's maps.
   The thumbnails without names (`showsLabels: false`) have it too, unless it turns out too busy there.

## Decided (2026-12-12)

- **Where:** on every map where heights are there: the Map tab, the route and course maps, the drawing, the small
  route pictures, and the Mac's maps.
- **Strength:** strong, like a topographic map: hills and valleys stand out, and hilly places get darker. The night map
  has it a little weaker, so it doesn't turn black.
- **A switch:** yes. "Hill Shading" and "Contour Lines", each on by default, kept on the device, for every map: on the
  iPhone in More ▸ Map Data and in the Map Type sheet (under "All Maps"), on the Mac in the View menu.
- **Contour lines: now**, in this ticket. Proposed: made from the same grids for the frame being drawn (marching
  squares), smoothed a little; brown, thin, every fifth line (the index line) thicker with its height written along it
  from zoom 14. Interval by zoom: 100 m from zoom 11, 50 m from 12, 20 m from 13.5, 10 m from 15; none below zoom 11.
  Drawn over the shade and the land fills, under water, roads, paths and names; height labels give way to other names.

## Not in this ticket

3D terrain, shade on the Watch (it has no grids), smoothing the surface model's forest
and buildings out of the shade.

## As built (2026-12-12)

- **GeoMapKit** (its question 74): `HeightSource` in `Elevation` (`grids(covering:reduction:)`, `HeightGrid.reduced(by:)`);
  `TerrainBuilder` in `MapRender` makes `MapScene.terrain` for the frame: the shade with Horn's method from heights read no
  finer than the grid and filled in on a smooth surface when zoomed in (no facets), the lines with marching squares every
  two points, smoothed once; `MapStyle.hillShade` and `MapStyle.contours`, on layer 13 (over the land fills, under water,
  buildings, roads and names); `View.mapTerrain(_:)` gives a `MapTerrain` to the maps, drawn into the cached image.
  Standard and winter: shadow at 78 %, highlight at 40 %, zoom 9 to 17; dark: weaker; the Watch: none.
- **The app:** `MapHeights` reads the grids of `Maps/Heights` for the maps, reduced zoomed out, keeping up to 48 MB and
  remembering blocks without a grid; `MapTerrainState` counts changes of the grids (grids from the Mac on the iPhone, grids
  made on the Mac), so the maps draw again; `appMapTerrain()` on every `MapView` (the Map tab, route and course maps and
  their small pictures, the map preview, the drawing). The switches are `@AppStorage` (`mapHillShading`,
  `mapContourLines`): `MapTerrainToggles` on the iPhone, `MapTerrainCommands` in the Mac's View menu.
- **The credit:** the Copernicus credit in More ▸ Map Data now names the hill shading and contour lines too. The map's own
  corner keeps only the OpenStreetMap credit.
- **Tuned on real land** (the N60 E010 file round Mjøsa): five frames of 600 × 450 points in 0.38 s on a Mac (debug).
  Not yet seen on the iPhone itself.

