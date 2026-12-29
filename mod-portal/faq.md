# The guide

The window opens with the Bézierio button at the top left. It has three sections: Curve, Layers and Build.

## How do I draw a curve?

Take the pointer (the pointer button, or Alt+Z):

- click empty ground to add a point at the end;
- click a point to select it, then click elsewhere to move it there;
- drag a point to move it (the pointer is a pencil; you can choose the plain pointer in the settings);
- Shift + click near the curve to insert a point;
- Alt + mouse wheel selects the next or previous point;
- right-click deselects, or removes the point under the cursor;
- right-click on empty ground lets go of the drawing, and your next click starts a new one;
- click another drawing's curve to select it.

Toggle **Draw** to see the curve and its points. The circular arrows close the loop, ⇄ reverses the direction (the layers swap sides), and the point list lets you type coordinates. Export and import share a curve as a string, or as plain JSON.

## How do I make exact shapes, or draw freehand?

The drop-down next to the pointer picks the curve type: the smooth curve, a circle, ellipse, arc, rectangle, polygon, spiral or wave, or freehand.

A shape has tabs for the ways to define it, from the numbers you know: a centre and a radius, three points on an arc, two foci, and so on. The window asks for one step at a time, which you click on the map or type in, and you can go back to any step to change it. Rectangles can be tilted and have rounded corners, arcs and spirals can go either way round, and spirals can be Archimedean or logarithmic.

With **Freehand**, drag to draw, and hold Shift while dragging to add to the end of what you drew.

## How do I work with several drawings?

Each drawing has its own curve, layer preset, and Draw and Preview toggles. Click a drawing's curve to select it.

While you hold the pointer, the icons beside the drawing do what the window's buttons do: Draw, Preview, the three builds and Generate blueprint. The first one moves the whole curve: drag it, or click it and then the place to move to.

The list button beside the drawing's name opens the **drawing manager**: all your drawings, in folders. There you can show, hide, move, rename, copy and delete them, and export or import them as a string or a blueprint book. Its move button moves everything in a folder at once.

A drawing stays on the surface you drew it on; a copy goes to the surface you're on.

## How do layers work?

Layer 0 runs along the middle. Layers 1, 2, ... stack to the right of the direction of travel, −1, −2, ... to the left. Use the + bars to add a layer, and set it up with its item or settings button:

- its kind, which comes from the item you choose;
- an Offset (gap to the next layer in);
- the settings of its kind: width, spacing, wires, facing, ammo, lines, signals, and so on (hover for tooltips).

The two toggles in front of a layer choose whether it's built and whether it's drawn in the preview.

What layers can hold:

- walls and floor tiles, in a checkerboard if you like;
- electric poles, wired red and green, or placed smartly so everything in the build gets power;
- turrets facing outward or inward, with targeting priorities, and an inserter or pipe feed from a belt or pipe layer next to them;
- radars, solar panels, accumulators, roboports, lightning rods, lamps, land mines;
- belts and pipes as continuous lines, with undergrounds and pumps;
- rails, following the curve as best they can, with signals; elevated rails too.

Rails can't follow every curve exactly. With **Follow the rails**, above the layer list, all layers are laid out from the track instead of the curve: walls beside it stay clear of it, and parallel tracks stay evenly spaced.

**Signal crossings**, on by default for rails, puts signals where the new track crosses other track, so you can draw a railway across your network and run trains on it. The track you had gets signals too, and some of its signals may be upgraded or removed; undo brings them back. Existing track with no signals counts as used both ways. Trains up to the signal spacing (6 wagons at least) don't stop on a crossing; for longer ones, raise the signal spacing. On its own it doesn't connect the tracks.

**Connect to track**, off by default, turns those crossings into junctions: trains can turn from each track onto the other, every way the tracks' directions allow. End the new track at an existing one for a T-junction, beside one for a siding, or near a loose end to join it. Your trains may start using the new track as a shortcut. Turns that don't fit are left out and marked.

**Other level**, off by default and only with the Elevated Rails mod, does the same between elevated and ground track, with ramps. *Ramp per turn* keeps trains out of each other's way but needs the most room: about 95 x 95 tiles where two double lines cross. *Shared ramps* leads all turns over one ramp up and one down: smaller, but one train at a time on each ramp.

Quality items can be selected, and are used in the build.

## How do I save and share layers?

The preset bar above the layers saves and switches layer stacks. The ready-made ones are in a folder named **Built-in**. Drawings that use the same preset all change with it.

Its list button opens the **preset manager**, with folders like the drawing manager's, to rename and hide presets, and to share a whole collection as a string or a blueprint book. Single presets can be shared as strings or plain JSON.

## What do the preview and its warnings show?

Toggle **Preview** to see what would be built, coloured by layer. The summary shows the length and the items needed, and warns about bends too tight for the inner layers, pole gaps, broken belt lines, rail crossings with no room for signals, rail connections left out, and entities that won't get power, ammo or fluid. It also counts the signals a build removes from existing track. Click a warning to highlight them.

## What's the difference between Build, Force build and Super-forced build?

- **Build** places ghosts wherever nothing is in the way.
- **Force build** also marks trees, rocks and cliffs in the way for deconstruction, and lays landfill (on water), foundation (on lava) and so on where the ground can't take what's planned.
- **Super-forced build** also marks for deconstruction your own buildings that are in the way.

In the map editor or cheat mode, the build is real straight away.

While it plans or builds, the summary shows the progress. You can press Build for several drawings; they're built one after another. The ✕ beside the progress cancels all builds, the waiting ones too. One undo takes back a whole build order; for large ones, over several ticks, so the game doesn't freeze.

## Can I get a blueprint instead?

Yes. **Generate blueprint** puts the build in your cursor, snapping onto the preview. The blueprint remembers the curve and preset it was made from: **Load from generated blueprint** makes a new drawing with them.

## It's slow, or clashes with another mod. What can I change?

Planning, preview and building take a moment for big curves. In the map settings:

- *Work per tick* trades speed against smoothness;
- *Preview limit* sets how many objects previews may draw;
- *Spread undo* can be turned off if another mod that changes undo clashes with Bézierio's;
- *Curve pencil* turns the pencil off for everyone; Freehand goes with it.
