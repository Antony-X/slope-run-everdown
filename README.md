# Slope Run and Everdown

Two fast games about a ball that rolls downhill, made with [Godot](https://godotengine.org) 4.8. Both are free, open source and run offline.

![Slope Run, inside a tunnel with speed arrows](images/slope-run-tunnel.jpg)

## Slope Run

One track, straight down a steep slope. The ball gets faster the whole time, and every tunnel with arrows gives it a hard push.
Stay on the track and don't touch anything red.

| | |
|---|---|
| ![Riding over the top of a tunnel](images/slope-run-roof.jpg) | ![A tunnel with red walls](images/slope-run-red-tunnel.jpg) |
| Go through a tunnel, or ride up its side and over the top | Red walls end the run |
| ![Flying over a gap](images/slope-run-jump.jpg) | ![Passing a moving red block](images/slope-run-blocks.jpg) |
| Gaps, big jumps, half pipes and winding tracks | Later come moving blocks, and the colours change |

| Key | What it does |
|---|---|
| A and D, left and right arrows, or the mouse | Steer |
| Shift | Slow motion |
| Space | Play again after a crash |
| E | Continue after a crash |
| R | Restart |
| Esc | Pause |

## Everdown

An endless sky full of ramps. Pick any direction, keep falling, and race five rivals on the way down. You can't die. A bad landing only
costs you speed.

![Everdown, about to land on a ramp](images/everdown-violet.jpg)

| | | |
|---|---|---|
| ![Arrows on a ramp in a sunrise sky](images/everdown-sunrise.jpg) | ![A perfect landing in a deep green sky](images/everdown-deep.jpg) | ![Racing past a rival in a red sky](images/everdown-ember.jpg) |
| Arrows lead to gaps you can fly through | Land smoothly to keep your speed | Pass your rivals |

| Key | What it does |
|---|---|
| A and D, left and right arrows, or the mouse | Steer |
| Hold Space on a ramp, let go at its edge | Jump |
| Space in the air | Dive |
| Shift | Slow motion |
| R | Restart |
| Esc | Pause |

Everdown is an early version. Slope Run is the one we worked on last.

## Play

1. Download [Godot 4.8](https://godotengine.org/download), the standard version.
2. Download this repository with the green Code button, then Download ZIP, and unpack it.
3. Open Godot, choose Import, and pick `slope-run/project.godot` or `everdown/project.godot`.
4. Press F5.

Both games were made and tested on one Windows 11 PC with a strong graphics card. Other systems and slower cards have not been tried yet.

## Look inside

Both games use the same layout. `main.gd` runs every part in a fixed order each frame.

| Folder | What is in it |
|---|---|
| `ball/` | How the ball moves, and how it looks |
| `core/` | Shared state, controls, colours, and the formula for the shape of a ramp |
| `world/` | Builds the track or the field of ramps while you play |
| `camera/`, `fx/`, `sky/`, `sound/`, `ui/` | Camera, effects, sky, sound and the interface |
| `tests/` | Bots that play the game, checks for overlaps, and a lag test |

There are no model files. The ramps, the ball and the sky are built in code. All sounds and music come from one Python script,
`everdown/sound/render.py`.

In Slope Run every obstacle stores a line that a player can take through it. The bots ride that line, so if you add an obstacle nobody can
pass, the tests show it. They need Bash (Git Bash on Windows) and the path to Godot:

```bash
export GODOT="/c/path/to/Godot_v4.8-stable_win64_console.exe"
mkdir -p /tmp/out
bash slope-run/tests/bots.sh /tmp/out keys=1 lag=0.25
```

## Credits and licence

The code, pictures and sounds here are under the [MIT licence](LICENSE). You can use, change and share them.

Slope Run is inspired by Slope, the game by Rob Kay. We studied how that game plays to get a similar feel, then wrote our own from scratch. None of its code,
models or sounds are in this repository, and this project has no connection to its makers.
