#!/usr/bin/env python3
"""Draw one room as a picture, for looking at rather than for the build.

A development aid. It is not part of CI and the game does not need it. It needs Python 3 and
Pillow (`pip install pillow`); the project toolchain is Godot only, which is why this lives outside
the build.

It derives nothing. Every number it draws comes from `generated/room_facts.json`, which
`src/cli/validate_data.gd` writes after a clean validation: the derived lift window, the walk from
the brake to the lift, the channel order the surface can open, and the tick constants. If that file
is missing, or older than the data, this refuses to draw rather than show a number the game no
longer uses.

    godot --headless --path . --script res://src/cli/validate_data.gd
    python3 tools/render_room.py room.pump_hall /tmp/pump_hall.png

The picture is the point. It caught a circular room (Pump Hall's brake shaft stood behind the gate
it opens) and a stale window (a renderer that had hardcoded 30 after the window became derived), and
neither was visible in a test that passed.
"""
import glob
import json
import os
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit("needs Pillow: pip install pillow (this is a development aid, not a build step)")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FACTS = os.path.join(ROOT, "generated", "room_facts.json")
DATA = os.path.join(ROOT, "data")


def facts():
    if not os.path.exists(FACTS):
        sys.exit("no %s: run `godot --headless --path . --script res://src/cli/validate_data.gd` first" % FACTS)
    if os.path.getmtime(FACTS) < max(os.path.getmtime(p) for p in glob.glob(DATA + "/**/*.json", recursive=True)):
        sys.exit("%s is older than the data: re-run the validator, then draw" % FACTS)
    return json.load(open(FACTS))


def room_defs(rid):
    for p in glob.glob(DATA + "/rooms/*.json"):
        for d in json.load(open(p))["defs"]:
            if d.get("id") == rid:
                return d
    sys.exit("no room def %s" % rid)


def related(rid, kind):
    out = []
    for p in glob.glob(DATA + "/rooms/*.json"):
        for d in json.load(open(p))["defs"]:
            if d.get("type") == kind and d.get("room") == rid:
                out.append(d)
    return out


def font(size, bold=False):
    path = "/usr/share/fonts/truetype/dejavu/DejaVuSans%s.ttf" % ("-Bold" if bold else "")
    try:
        return ImageFont.truetype(path, size)
    except OSError:
        return ImageFont.load_default()


def main(rid, out):
    doc = facts()
    if rid not in doc["rooms"]:
        sys.exit("no facts for %s: rooms are %s" % (rid, ", ".join(sorted(doc["rooms"]))))
    f = doc["rooms"][rid]
    ticks = doc["ticks"]
    R = room_defs(rid)
    gates = related(rid, "gate")
    shafts = related(rid, "shaft")
    fixtures = related(rid, "fixture")

    S, PAD, TOP = 36, 28, 64
    sw, sh = f["surface_grid"]
    uw, uh = f["under_grid"]
    f_big, f_md, f_sm = font(18, True), font(11), font(10)

    title = "%s  -  %s  -  surface %dx%d, under %dx%d" % (f["title"], rid, sw, sh, uw, uh)
    sub = "channel order the surface can open: %s   (every shaft mouth reached)" % (
        ", ".join(str(c) for c in f["channel_order"]) or "none")
    legend = [("wall", (52, 58, 64)), ("floor", (78, 86, 92)), ("gate", (168, 120, 40)),
              ("span (brake held)", (36, 86, 120)), ("shaft mouth", (86, 170, 110)),
              ("entry", (240, 240, 240)), ("landing", (232, 196, 106)),
              ("brake station", (200, 90, 70)), ("lift exit", (232, 196, 106)), ("fixture", (200, 200, 140))]
    note = "lift window %d ticks, from the room facts file, not from this script" % f["lift_window_ticks"]

    probe = ImageDraw.Draw(Image.new("RGB", (1, 1)))
    W = int(max(max(sw, uw) * S + PAD * 2,
                probe.textlength(title, font=f_big) + PAD * 2,
                probe.textlength(sub, font=f_md) + PAD * 2,
                probe.textlength(note, font=f_sm) + PAD * 2,
                sum(20 + probe.textlength(l, font=f_sm) + 20 for l, _ in legend) + PAD * 2)) + 8
    H = TOP + sh * S + 72 + uh * S + 104
    img = Image.new("RGB", (W, H), (16, 20, 24))
    dr = ImageDraw.Draw(img)
    dr.text((PAD, 14), title, font=f_big, fill=(232, 196, 106))
    dr.text((PAD, 40), sub, font=f_md, fill=(170, 180, 190))

    def box(cx, cy, oy):
        return (PAD + cx * S, oy + cy * S, PAD + cx * S + S - 2, oy + cy * S + S - 2)

    oy = TOP
    blocked = set(tuple(c) for c in R["layers"]["surface"].get("blocked", []))
    cross = set(tuple(c) for c in R.get("crossing", {}).get("surface_cells", []))
    gc = {tuple(g["surface_cell"]): g for g in gates}
    sc = {tuple(s["surface_cell"]): s for s in shafts}
    for y in range(sh):
        for x in range(sw):
            t = (x, y)
            b = box(x, y, oy)
            col = (52, 58, 64) if t in blocked else ((168, 120, 40) if t in gc else ((36, 86, 120) if t in cross else (78, 86, 92)))
            dr.rectangle(b, fill=col)
            if t in gc:
                dr.rectangle(b, outline=(232, 196, 106), width=2)
                dr.text((b[0] + 5, b[1] + 10), "g%d" % gc[t]["channel"], font=f_md, fill=(20, 20, 20))
            if t in cross:
                dr.text((b[0] + 3, b[1] + 10), "span", font=f_md, fill=(210, 230, 255))
            if t in sc:
                dr.ellipse((b[0] + 7, b[1] + 7, b[2] - 7, b[3] - 7), fill=(86, 170, 110))
                dr.text((b[0] + 11, b[1] + 10), "s%d" % sc[t]["channel"], font=f_md, fill=(10, 25, 15))
    for fx in fixtures:
        if str(fx.get("layer", "")) != "surface":
            continue
        c = fx["cell"]
        b = box(c[0], c[1], oy)
        dr.rectangle((b[0] + 4, b[1] + 4, b[2] - 4, b[3] - 4), outline=(200, 200, 140), width=2)
        dr.text((b[0] + 2, b[1] + 13), str(fx.get("label", "")).split(" ")[0][:7], font=f_sm, fill=(220, 220, 160))
    for name, cc, col in (("in", R["doors"]["surface_entry"], (240, 240, 240)),
                          ("out", R["doors"]["landing"], (232, 196, 106))):
        b = box(cc[0], cc[1], oy)
        dr.rectangle(b, outline=col, width=2)
        dr.text((b[0] + 4, b[3] - 16), name, font=f_md, fill=col)

    oy2 = oy + sh * S + 72
    ublock = set(tuple(c) for c in R["layers"]["under"].get("blocked", []))
    stations = {str(s["id"]): s for s in R["layers"]["under"]["stations"]}
    dr.text((PAD, oy2 - 24), "under: the brake-to-lift walk is the bet", font=f_md, fill=(170, 180, 190))
    for y in range(uh):
        for x in range(uw):
            dr.rectangle(box(x, y, oy2), fill=(52, 58, 64) if (x, y) in ublock else (78, 86, 92))

    cr = R.get("crossing", {})
    if cr:
        a = stations[str(cr["under_brake_station"])]["cell"]
        z = stations[str(cr["under_lift_exit_station"])]["cell"]
        G = R["layers"]["under"]["grid"]
        par = {tuple(a): None}
        q = [tuple(a)]
        head = 0
        path = None
        while head < len(q):
            c = q[head]
            head += 1
            if c == tuple(z):
                path = []
                k = c
                while k is not None:
                    path.append(k)
                    k = par[k]
                break
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = (c[0] + dx, c[1] + dy)
                if not (0 <= n[0] < G[0] and 0 <= n[1] < G[1]) or n in ublock or n in par:
                    continue
                par[n] = c
                q.append(n)
        if path:
            dr.line([(PAD + c[0] * S + S // 2, oy2 + c[1] * S + S // 2) for c in path],
                    fill=(232, 196, 106), width=3)
            # The walk costs one tick a cell in the sim; the window is derived at the slowest pace a
            # deliberate player is given, which is a different number and lives in the rules. Stating
            # the walk in ticks here would be the stale-number bug again, so it is stated in cells.
            dr.text((PAD, oy2 + uh * S + 10),
                    "brake to lift: %d cells; lift window %d ticks (derived: %d cells x %d ticks a deliberate action x 1.5)" % (
                        f["brake_to_exit_cells"], f["lift_window_ticks"], f["brake_to_exit_cells"],
                        ticks["slowest_ticks_per_action"]),
                    font=f_md, fill=(232, 196, 106))
    for fx in fixtures:
        if str(fx.get("layer", "")) != "under":
            continue
        c = fx["cell"]
        b = box(c[0], c[1], oy2)
        dr.rectangle((b[0] + 4, b[1] + 4, b[2] - 4, b[3] - 4), outline=(200, 200, 140), width=2)
    for sid, st in stations.items():
        c = st["cell"]
        b = box(c[0], c[1], oy2)
        brake = sid == str(cr.get("under_brake_station", ""))
        lift = sid == str(cr.get("under_lift_exit_station", ""))
        col = (200, 90, 70) if brake else ((232, 196, 106) if lift else (120, 150, 170))
        dr.ellipse((b[0] + 5, b[1] + 5, b[2] - 5, b[3] - 5), fill=col)
        dr.text((b[0] + 3, b[3] + 1), sid.split(".")[-1], font=f_sm, fill=(190, 200, 210))

    ly = H - 58
    lx = PAD
    for label, col in legend:
        dr.rectangle((lx, ly, lx + 15, ly + 15), fill=col)
        dr.text((lx + 20, ly + 2), label, font=f_sm, fill=(190, 200, 210))
        lx += 20 + probe.textlength(label, font=f_sm) + 20
    dr.text((PAD, ly + 26), note, font=f_sm, fill=(150, 200, 160))
    img.save(out)
    print("wrote %s (%dx%d) from %s" % (out, img.size[0], img.size[1], os.path.relpath(FACTS, ROOT)))


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
