# Bézierio

Draw a curve, stack up layers of walls, floors, power lines, turrets, belts, pipes or rails along it, and build it all in one go: as ghosts for your robots, as a blueprint, or straight away in the map editor.

## Escape the grid
![An ore bus going around a lake](images/belt-bus.png "A belt bus")

## Exploit choke points
![A wall with gun turrets, between two lakes](images/gun-turret-wall.png "A gun turret wall")

## Adapt to the world
![A wall with flamethrower turrets, guarding a coal patch](images/fluid-turret-wall.png "A flamethrower wall")

## Express yourself!

![A spiral of rainbow lamps](images/rainbow-spiral.png "A rainbow spiral")

## Go nuts!
![A double-track railway with poles alongside](images/railway.png "A railway")

## Pentagons - bestagons, amirite guys?
![A pentagon flamer wall](images/pentagon.png "A pentagon")

## All of it controlled from a GUI
![The GUI with a build preview in view](images/expanded-gui.png "The GUI")

## What it does

- **Curves:**:
    - smooth curve through any number of control points
    - circle
    - ellipse
    - circular arc, either way round
    - rounded rectangle, tilted if you like
    - regular polygon
    - spiral, Archimedean or logarithmic, either way round
    - sine-wave
    - freehand: just draw it with the pencil
    - each shape set up step by step from the numbers you know: centre and radius, three points on an arc, two foci, ...
- **As many drawings as you like**, all on the map at once:
    - each with its own curve, layer preset, and toggles to show the curve and the preview;
    - click one to select it, and use the icons beside it to move, preview and build;
    - keep them in folders, and hide, move or share a whole folder in one go.
- **Layers** side by side along the curve, each with its own item and settings:
    - walls and floor tiles, in a checkerboard if you like;
    - electric poles, wired red and green, or placed smartly so everything in the build gets power;
    - turrets facing outward or inward, with targeting priorities, and an inserter or pipe feed from a belt or pipe layer next to them;
    - radars, solar panels, accumulators, roboports, lightning rods, lamps, land mines;
    - belts and pipes as continuous lines, with undergrounds and pumps;
    - rails following the curve as best they can, with signals; elevated rails supported.
- **Presets:** save layer stacks, and share them (or curves, or drawings) as strings or plain JSON. A preset manager to keep them in folders, rename and hide them, and to share a whole collection as a string or a blueprint book. Drawings that use the same preset all change with it.
- **Builds** like the game's: Build, Force build and Super-forced build. One undo takes back a whole build order; for large ones, over several ticks, so the game doesn't freeze.
- **Blueprints** that snap onto the preview and remember the curve and preset they were made from.
- Calculations, planning and building are all spread over many ticks, so the game keeps running smoothly.

## How to use

![A demonstration](images/demo.webm "Demo")

1. **Open the window** with the Bézierio button at the top left. It has three sections: Curve, Layers and Build.

2. **Draw the curve.** Take the pointer (the pointer button, or Alt+Z):

    - click empty ground to add a point at the end;
    - click a point to select it, then click elsewhere to move it there;
    - Shift + click near the curve to insert a point;
    - Alt + mouse wheel selects the next or previous point;
    - right-click deselects, or removes the point under the cursor;
    - right-click on empty ground lets go of the drawing, and your next click starts a new one;
    - click another drawing's curve to select it.

    The drop-down next to the pointer picks the curve type. A shape (circle, ellipse, arc, rectangle, polygon, spiral, wave) has tabs for the ways to define it; the window asks for one step at a time, which you click on the map or type in, and you can go back to any step to change it. The pointer is a pencil: besides clicking, you can drag a control point to move it (or choose the plain pointer in the settings). With **Freehand**, drag to draw, and hold Shift while dragging to add to the end of what you drew. The host can turn the pencil off for everyone (map setting Curve pencil); Freehand goes with it. The circular arrows close the loop, ⇄ reverses the direction (the layers swap sides), and the point list lets you type coordinates. Export and import share a curve as a string.

    While you hold the pointer, the icons beside the drawing do what the window's buttons do: Draw, Preview, the three builds and Generate blueprint. The first one moves the whole curve: drag it, or click it and then the place to move to.

    The list button beside the drawing's name opens the **drawing manager**: all your drawings, in folders. There you can show, hide, move, rename, copy and delete them, and export or import them as a string or a blueprint book. Its move button moves everything in a folder at once. A drawing stays on the surface you drew it on; a copy goes to the surface you're on.

3. **Toggle Draw** to see the curve and its points.

4. **Set up the layers.**

    - layer 0 runs along the middle; layers 1, 2, ... stack to the right of the direction of travel, −1, −2, ... to the left;
    - use the + bars to add a layer;
    - configure a layer with its item or settings button:
        - its kind, specified by the item type you choose;
        - an Offset (gap to the next layer in);
        - the settings of its kind: width, spacing, wires, facing, ammo, lines, signals, and so on (hover for tooltips);
    - the two toggles in front of a layer choose whether it's built and whether it's drawn in the preview;
    - the preset bar above the list saves and switches layer stacks; its list button opens the preset manager, with folders like the drawing manager's.

5. **Toggle Preview** to see what would be built, coloured by layer. The summary shows the length and the items needed, and warns about bends too tight for the inner layers, pole gaps, and entities that won't get power, ammo or fluid (click a warning to highlight them).

6. **Build:**

    - **Build** places ghosts wherever nothing is in the way;
    - **Force build** also marks trees, rocks and cliffs in the way for deconstruction, and lays landfill (on water), foundation (on lava) and so on where the ground can't take what's planned;
    - **Super-forced build** also marks for deconstruction your own buildings that are in the way;
    - **Generate blueprint** puts the build in your cursor, snapping onto the preview. **Load from generated blueprint** makes a new drawing with the curve and preset from it.

    In the map editor or cheat mode, the build is real straight away. While it plans or builds, the summary shows the progress; its ✕ cancels it. You can press Build for several drawings; they're built one after another.

Planning, preview and building take a moment for big curves; *Work per tick* in the map settings trades speed against smoothness, and another map setting limits how many objects previews may draw. If another mod that changes undo clashes with Bézierio's, turn off *Spread undo* there.

## Known issues
Some build mistakes will crop up, not everything gets a warning, so some manual inspection and intervention is expected.

- Sometimes layers collide and override each other.
- Parallel belts in the same layer can collide with one another.
- Turrets don't always get properly fed; in most cases there should be a warning on that.
- Not everything scales well, so bigger/complex build jobs will still tank the UPS.
- Self intersecting curves are not handled, and neither are drawings that cross each other.

## AI disclosure
Claude opus 5.5 was heavily used in the development. If it's any consolation, the project was started in late 2023 by hand, touched here and there over the years, so there is some human written base to it all. But ultimately my ambition outgrew the scope I was able to manage in a LUA project, so I stopped working on it for over a year. That didn't end the dream of having this tool, so despite knowing how the community felt about AI work, I had to make it work.

## Compatibility

- Factorio 2.1.28 or newer.
- Space Age: works on every surface.
- Elevated rails are supported.
- Quality: quality items can be selected and will be used in the plan.

Feedback and crash logs are welcome on the mod portal or on GitHub.
