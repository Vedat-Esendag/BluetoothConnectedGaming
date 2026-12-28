# Rendered artwork

These scripts make the pictures in `assets/` (ADR-0014). You only need them to
change how something looks; building the app uses the finished files.

```sh
python3 -m venv /tmp/art && /tmp/art/bin/pip install bpy pillow numpy
cd tool/art && mkdir -p /tmp/balls /tmp/raw
PY=/tmp/art/bin/python

# FONT is any bold sans serif. The current numbers are Inter Bold (OFL).
$PY ball_textures.py FONT.ttf ../../assets/pool/numbers.png /tmp/balls

$PY sounds.py ../../assets/pool/sounds
$PY render_table.py /tmp/raw/table.png 90 40
$PY render_cue.py /tmp/raw/cue.png 90 64
$PY render_scenes.py lobby /tmp/balls /tmp/raw/lobby.png 2.5 32
$PY render_scenes.py rack  /tmp/balls /tmp/raw/rack.png 3 96
$PY render_scenes.py coins /tmp/balls /tmp/raw/coins.png 3 96
$PY render_scenes.py heads /tmp/balls /tmp/raw/heads.png 3 64
$PY render_scenes.py tails /tmp/balls /tmp/raw/tails.png 3 64

$PY finish.py /tmp/raw/table.png ../../assets/pool/table.jpg   # and so on
```

The table takes a few minutes on four cores, everything else about a minute or
two. For a quick look, lower the last two numbers: scale, then samples.

Table and ball measurements also live in `lib/games/pool/pool_art.dart` and
`shaders/pool_ball.frag`. Change them together.
