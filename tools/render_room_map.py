import json, collections
from PIL import Image, ImageDraw, ImageFont

room = None
for r in json.load(open('data/rooms/room_shaft_nine.json'))['defs']:
    if r.get('type') == 'room' and r['id'] == 'room.shaft_nine':
        room = r
fits = json.load(open('data/rooms/fittings_shaft_nine.json'))['defs']

GW, GH = room['layers']['under']['grid']
CELL = 64
PAD = 90
W = GW * CELL * 2 + PAD * 3
H = GH * CELL + PAD * 2 + 60
img = Image.new('RGB', (W, H), (24, 26, 30))
d = ImageDraw.Draw(img)
try:
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
    big = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 22)
    small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 12)
except Exception:
    font = big = small = ImageFont.load_default()

def layer(origin_x, name, colour, title):
    grid = room['layers'][name]['grid']
    blocked = {tuple(c) for c in room['layers'][name].get('blocked', [])}
    d.text((origin_x, PAD - 40), title, fill=colour, font=big)
    for x in range(grid[0]):
        for y in range(grid[1]):
            x0, y0 = origin_x + x * CELL, PAD + y * CELL
            fill = (38, 41, 47) if (x, y) not in blocked else (18, 18, 20)
            d.rectangle([x0, y0, x0 + CELL - 2, y0 + CELL - 2], fill=fill, outline=(60, 64, 72))
            if (x, y) in blocked:
                d.line([x0, y0, x0 + CELL - 2, y0 + CELL - 2], fill=(70, 70, 75), width=1)
                d.line([x0 + CELL - 2, y0, x0, y0 + CELL - 2], fill=(70, 70, 75), width=1)
    return grid, blocked

def cell_box(origin_x, c):
    return [origin_x + int(c[0]) * CELL, PAD + int(c[1]) * CELL,
            origin_x + int(c[0]) * CELL + CELL - 2, PAD + int(c[1]) * CELL + CELL - 2]

# under
uox = PAD
ugrid, ublocked = layer(uox, 'under', (120, 190, 255), 'UNDER LAYER (what the under player feels)')
# surface
sox = PAD * 2 + GW * CELL
sgrid, sblocked = layer(sox, 'surface', (255, 200, 120), 'SURFACE LAYER (what the surface player sees)')

stations = room['layers']['under']['stations']
cells = {s['id']: s['cell'] for s in stations}
start = room.get('under_start_station', '')
crossing = room.get('crossing', {})
exit_station = crossing.get('under_lift_exit_station', '')
brake = crossing.get('under_brake_station', '')

# path from the brake station to the exit, on the under grid, avoiding blocked cells
def bfs(a, b):
    start_c, goal = tuple(a), tuple(b)
    seen = {start_c: None}
    q = collections.deque([start_c])
    while q:
        cur = q.popleft()
        if cur == goal:
            path = []
            while cur:
                path.append(cur); cur = seen[cur]
            return list(reversed(path))
        for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)):
            n = (cur[0]+dx, cur[1]+dy)
            if 0 <= n[0] < ugrid[0] and 0 <= n[1] < ugrid[1] and n not in ublocked and n not in seen:
                seen[n] = cur; q.append(n)
    return []

path = bfs(cells[brake], cells[exit_station]) if brake in cells and exit_station in cells else []
for (x, y) in path:
    x0, y0 = uox + x * CELL, PAD + y * CELL
    d.rectangle([x0 + 6, y0 + 6, x0 + CELL - 8, y0 + CELL - 8], outline=(90, 220, 140), width=3)

legend = []
for s in stations:
    box = cell_box(uox, s['cell'])
    sid = s['id']
    col = (255, 90, 90) if sid == exit_station else ((255, 210, 90) if sid == brake else (150, 255, 170))
    d.rectangle(box, outline=col, width=3)
    d.text((box[0] + 18, box[1] + 18), sid.split('.')[-1], fill=col, font=font)
    legend.append((sid, col, "start" if sid == start else ("brake" if sid == brake else ("lift exit" if sid == exit_station else "working bay"))))

for f in fits:
    if f.get('surface_cell'):
        box = cell_box(sox, f['surface_cell'])
        col = {'shaft': (140, 200, 255), 'gate': (200, 160, 255), 'repair': (255, 170, 120)}.get(f['type'], (200, 200, 200))
        d.rectangle(box, outline=col, width=3)
        d.text((box[0] + 2, box[1] + 2), f['type'], fill=col, font=small)
        if f.get('channel') is not None:
            d.text((box[0] + 2, box[3] - 14), "ch %s" % f['channel'], fill=col, font=small)

doors = room.get('doors', {})
for label, c in (('surface entry', doors.get('surface_entry')), ('landing', doors.get('landing')), ('under entry', doors.get('under_entry'))):
    ox = sox if 'surface' in label or label == 'landing' else uox
    box = cell_box(ox, c)
    d.rectangle(box, outline=(240, 240, 240), width=2)
    d.text((box[0] + 2, box[3] + 3), label, fill=(235, 235, 235), font=small)

y = PAD + GH * CELL + 10
for sid, col, role in legend:
    d.text((PAD, y), "%s  —  %s at %s" % (sid, role, cells[sid]), fill=col, font=small)
    y += 18
notes = [
    "Shaft Nine as the data draws it.  Under: %s" % ", ".join("%s at %s" % (s['id'], s['cell']) for s in stations),
    "start: %s   brake: %s   lift exit: %s   detour: %s" % (start, brake, exit_station, crossing.get('under_lift_detour_stations')),
    "green line: the under walk from the brake station to the lift exit, on the under grid (%d cells)" % max(0, len(path) - 1),
]
y += 8
for n in notes:
    d.text((PAD, y), n, fill=(220, 220, 225), font=small)
    y += 20
img.save('/downloads/shaft_nine_map.png')
print("saved", '/downloads/shaft_nine_map.png', img.size, "path len", len(path))
