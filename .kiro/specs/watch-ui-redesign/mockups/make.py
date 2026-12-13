#!/usr/bin/env python3
"""Watch UI redesign mock-ups (design.md "Mock-ups"). Writes one HTML file per screen at the
watch size in points and renders it to PNG at 2x with headless Chrome. Stand-in font: DejaVu
Sans Condensed (SF Compact is not available on Linux). Run: python3 make.py"""
import os, subprocess
HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = os.path.expanduser("~/bin/google-chrome")
ACC, AMB, BAD, BADT, HOME, AWAY, MUT, DIM = "#00AA55", "#FFAA00", "#AA0000", "#FF453A", "#55AAFF", "#FFFF55", "#AAAAAA", "#555555"
SIZES = {"42": (187, 223, 31), "40": (162, 197, 28)}

CSS = """
*{box-sizing:border-box;margin:0;padding:0}
body{background:#000;color:#fff;font-family:'DejaVu Sans Condensed','DejaVu Sans',sans-serif;overflow:hidden}
.scr{position:relative;width:%(w)dpx;height:%(h)dpx;background:#000;border-radius:%(r)dpx;overflow:hidden}
.abs{position:absolute}
.time{right:12px;top:8px;font-size:16px;font-weight:bold}
.hdr{left:12px;top:8px;font-size:15px;font-weight:bold;max-width:%(hw)dpx;white-space:nowrap;overflow:hidden}
.content{left:0;top:%(top)dpx;width:%(w)dpx;height:%(ch)dpx}
.bar{left:8px;width:%(bw)dpx;height:40px;top:%(bt)dpx;border-radius:20px;display:flex;align-items:center;justify-content:center;font-size:17px;font-weight:bold}
.pill{height:30px;min-width:54px;border-radius:15px;display:flex;align-items:center;justify-content:center;font-size:22px;font-weight:bold;color:#000;padding:0 10px}
.lbl{font-size:13px;color:%(mut)s}
.val{font-size:18px;font-weight:bold}
.clock{font-weight:bold;letter-spacing:-1px;text-align:center;width:100%%;font-variant-numeric:tabular-nums}
.row{display:flex;align-items:center}
.dots{right:3px;display:flex;flex-direction:column;gap:5px;align-items:center}
.dot{width:5px;height:5px;border-radius:3px;background:%(mut)s}
.dot.on{width:7px;height:7px;border-radius:4px;background:#fff}
svg{display:inline-block;vertical-align:middle}
"""

def ico(name, color="#fff", s=14):
    p = {
        "heart": '<path d="M12 21s-7-4.6-9.3-9C1 8.5 3 5 6.5 5c2 0 3.3 1 5.5 3 2.2-2 3.5-3 5.5-3C21 5 23 8.5 21.3 12 19 16.4 12 21 12 21z"/>',
        "flag": '<path d="M5 3h2v18H5z"/><path d="M7 4h11l-2.5 4L18 12H7z"/>',
        "loc": '<path d="M21 3 3 10.5l7.5 3 3 7.5z"/>',
        "locslash": '<path d="M21 3 3 10.5l7.5 3 3 7.5z" opacity=".5"/><path d="M3 3l18 18" stroke="%s" stroke-width="2.5"/>' % color,
        "lock": '<rect x="5" y="10" width="14" height="11" rx="2"/><path d="M8 10V7a4 4 0 0 1 8 0v3" fill="none" stroke="%s" stroke-width="2.5"/>' % color,
        "play": '<path d="M7 4l13 8-13 8z"/>',
        "stop": '<rect x="5" y="5" width="14" height="14" rx="2"/>',
        "pause": '<rect x="5" y="4" width="5" height="16" rx="1"/><rect x="14" y="4" width="5" height="16" rx="1"/>',
        "chev": '<path d="M8 4l8 8-8 8" fill="none" stroke="%s" stroke-width="3"/>' % color,
        "chev2": '<path d="M4 4l8 8-8 8M12 4l8 8-8 8" fill="none" stroke="%s" stroke-width="3"/>' % color,
        "flame": '<path d="M12 2c1 4 6 6 6 12a6 6 0 0 1-12 0c0-3 2-5 3-7 0 2 1 3 2 3 0-3-1-5 1-8z"/>',
        "check": '<path d="M4 12l5 5L20 6" fill="none" stroke="%s" stroke-width="3.2"/>' % color,
        "x": '<path d="M5 5l14 14M19 5L5 19" stroke="%s" stroke-width="3.2"/>' % color,
        "ball": '<circle cx="12" cy="12" r="10" fill="none" stroke="%s" stroke-width="2"/><path d="M12 7l4 3-1.5 4.5h-5L8 10z"/>' % color,
        "whistle": '<circle cx="9" cy="14" r="6"/><path d="M9 8h12v5h-7z"/><rect x="3" y="5" width="4" height="3" rx="1"/>',
        "trash": '<path d="M5 7h14l-1.2 14H6.2z"/><rect x="4" y="4" width="16" height="2.5" rx="1"/><rect x="9" y="2" width="6" height="2.5" rx="1"/>',
        "save": '<path d="M12 3v11M7 9l5 5 5-5" fill="none" stroke="%s" stroke-width="2.6"/><path d="M4 17h16v3H4z"/>' % color,
        "checkered": '<path d="M5 3h2v18H5z"/><path d="M7 4h12v8H7z" fill="none" stroke="%s" stroke-width="1.5"/><path d="M7 4h3v4H7zM13 4h3v4h-3zM10 8h3v4h-3zM16 8h3v4h-3z"/>' % color,
        "gear": '<circle cx="12" cy="12" r="7" fill="none" stroke="%s" stroke-width="3.5" stroke-dasharray="3 2.5"/><circle cx="12" cy="12" r="3"/>' % color,
        "sync": '<path d="M4 12a8 8 0 0 1 14-5M20 12a8 8 0 0 1-14 5" fill="none" stroke="%s" stroke-width="2.4"/><path d="M18 2v6h-6zM6 22v-6h6z"/>' % color,
    }[name]
    return '<svg width="%d" height="%d" viewBox="0 0 24 24" fill="%s">%s</svg>' % (s, s, color, p)

def zonebar(z, col):
    return '<div class="row" style="gap:2px;margin-top:2px;justify-content:flex-end">' + "".join(
        '<div style="width:6px;height:3px;border-radius:1px;background:%s"></div>' % (col if i < z else DIM) for i in range(5)) + "</div>"

def page(name, size, header, content, bar=None, extra="", sys_time=True, ao=False):
    w, h, top = SIZES[size]
    bt = h - 4 - 40
    ch = bt - 4 - top
    css = CSS % dict(w=w, h=h, r=int(w * 0.2), hw=int(w * 0.55), top=top, ch=ch, bw=w - 16, bt=bt, mut=MUT)
    bar_html = ""
    if bar:
        label, fill, fg = bar
        if fill is None:
            bar_html = '<div class="abs bar" style="border:2px solid %s;color:%s">%s</div>' % (MUT, MUT, label)
        else:
            bar_html = '<div class="abs bar" style="background:%s;color:%s">%s</div>' % (fill, fg, label)
    html = """<!doctype html><html><head><meta charset="utf-8"><style>%s</style></head><body>
<div class="scr">%s%s<div class="abs content">%s</div>%s%s</div></body></html>""" % (
        css,
        '<div class="abs time" style="%s">10:09</div>' % ("color:#888" if ao else "") if sys_time else "",
        '<div class="abs hdr">%s</div>' % header if header else "",
        content, bar_html, extra)
    hp = os.path.join(HERE, name + ".html")
    with open(hp, "w") as f:
        f.write(html)
    png = os.path.join(HERE, name + ".png")
    subprocess.run([CHROME, "--headless", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=2",
                    "--window-size=%d,%d" % (w, h), "--screenshot=" + png, "file://" + hp],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.remove(hp)
    return png

def dp0(size="42", stoppage=False, locked=False, ao=False, garmin=False):
    w, h, top = SIZES[size]
    ch = h - 48 - top
    hero = 50 if size == "42" else 44
    pill = lambda t, c: ('<div class="pill" style="background:%s">%s</div>' % (c, t)) if not ao else \
        ('<div class="pill" style="border:2px solid %s;color:%s;background:none">%s</div>' % (c, c, t))
    frac = 0.62
    bar_fill = AMB if stoppage else ACC
    if garmin:
        score = '<div class="row" style="justify-content:center;gap:8px;margin-top:6px">%s<span style="font-size:15px;color:%s">1H</span>%s</div>' % (
            pill("2", HOME), MUT, pill("1", AWAY))
        prog = ""
    else:
        score = '<div class="row" style="justify-content:space-between;padding:0 0 0 8px">%s%s</div>' % (pill("2", HOME), pill("1", AWAY))
        left = '<span class="lbl">left</span>' if not stoppage else ""
        stop = '<span style="font-size:14px;color:%s;font-weight:bold">+01:12</span>' % AMB if stoppage and not ao else ""
        track = '<div style="flex:1;height:4px;border-radius:2px;background:%s;margin:0 6px;position:relative"><div style="position:absolute;left:0;top:0;height:4px;border-radius:2px;width:%d%%;background:%s"></div></div>' % (
            DIM, 100 if stoppage else int(frac * 100), bar_fill if not ao else MUT)
        prog = '<div class="row" style="padding:0 0 0 8px;height:18px">%s%s%s</div>' % (left if not ao else "", track, stop)
    clock = "46:12" if stoppage else "17:03"
    op = "opacity:.5;" if ao else ""
    metrics = '<div class="row" style="justify-content:space-between;padding:0 0 0 8px;%s"><div class="row" style="gap:4px">%s<span class="val">3.42<span class="lbl"> mi</span></span></div><div><div class="row" style="gap:4px">%s<span class="val">152</span></div>%s</div></div>' % (
        op, ico("flag", MUT), ico("heart", AMB), zonebar(4, AMB))
    body = '<div style="display:flex;flex-direction:column;justify-content:space-between;height:%dpx;padding:2px 12px 2px 0">%s<div class="clock" style="font-size:%dpx;line-height:%dpx;color:%s">%s</div>%s%s</div>' % (
        ch, score, hero, hero + 2, "#ddd" if ao else "#fff", clock, prog, metrics)
    extra = ""
    if garmin:
        # inset rounded-rect track along the display edge, clockwise from top centre
        r = int(w * 0.2) - 3
        per = 2 * (w - 6 + h - 6) - (8 - 2 * 3.1416) * r
        extra = '<svg class="abs" style="left:0;top:0" width="%d" height="%d"><rect x="3" y="3" width="%d" height="%d" rx="%d" fill="none" stroke="%s" stroke-width="4"/><rect x="3" y="3" width="%d" height="%d" rx="%d" fill="none" stroke="%s" stroke-width="4" stroke-dasharray="%.0f %.0f" stroke-dashoffset="%.0f"/></svg>' % (
            w, h, w - 6, h - 6, r, DIM, w - 6, h - 6, r, ACC, per * frac, per, -(w / 2 - 3 - r))
    bar = ("Sideline", ACC, "#000")
    if locked:
        bar = ('%s&nbsp;Sideline' % ico("lock", MUT, 15), "#333333", MUT)
    if stoppage and not locked:
        bar = ("Half time?", AMB, "#000")
    if ao:
        bar = (bar[0] if not locked else "Sideline", None, None)
    return body, ("" if garmin else ('<span style="color:%s">1H</span>' % ("#888" if ao else "#fff"))), bar, extra

def dots(n, cur, size="42"):
    w, h, top = SIZES[size]
    ch = h - 48 - top
    d = "".join('<div class="dot%s"></div>' % (" on" if i == cur else "") for i in range(n))
    return '<div class="abs dots" style="top:%dpx">%s</div>' % (top + ch // 2 - n * 5, d)

shots = []
b, hd, bar, ex = dp0(); shots.append(page("02-datapage0", "42", hd, b, bar, ex + dots(2, 0)))
b, hd, bar, ex = dp0(stoppage=True); shots.append(page("03-datapage0-stoppage-due", "42", hd, b, bar, ex + dots(2, 0)))
b, hd, bar, ex = dp0(locked=True); shots.append(page("04-datapage0-locked", "42", hd, b, bar, ex + dots(2, 0)))
b, hd, bar, ex = dp0(ao=True); shots.append(page("05-alwayson-datapage0", "42", hd, b, bar, ex, ao=True))
b, hd, bar, ex = dp0(garmin=True); shots.append(page("06-datapage0-garmin-variant", "42", hd, b, bar, ex))
b, hd, bar, ex = dp0(size="40"); shots.append(page("07-datapage0-40mm", "40", hd, b, bar, ex + dots(2, 0, "40")))

def mrow(icon, val, unit, label=None):
    return '<div class="row" style="gap:7px;padding:0 14px 0 10px;height:30px">%s<span class="val" style="font-size:21px">%s</span><span class="lbl" style="margin-left:auto">%s</span></div>' % (icon, val, unit)
dp1 = '<div style="display:flex;flex-direction:column;justify-content:space-around;height:100%%">%s%s%s%s</div>' % (
    mrow(ico("play", ACC, 15), "38:12", "Playing Time"), mrow(ico("chev", MUT, 15), "12.4", "km/h"),
    mrow(ico("chev2", MUT, 15), "24.1", "Max km/h"), mrow(ico("flame", AMB, 15), "312", "kcal"))
shots.append(page("08-datapage1", "42", "1H", dp1, ("Sideline", ACC, "#000"), dots(2, 1)))

pre = '''<div style="display:flex;flex-direction:column;align-items:center;justify-content:space-around;height:100%%">
<div class="clock" style="font-size:30px">45 min × 2</div>
<div class="row" style="gap:8px">
 <div class="row" style="gap:4px;border:1.5px solid %s;border-radius:14px;padding:3px 9px;font-size:15px">%s OK</div>
 <div class="row" style="gap:4px;border:1.5px solid %s;border-radius:14px;padding:3px 9px;font-size:15px">%s 72</div></div>
<div class="row lbl" style="gap:5px">%s 2 not synced</div></div>''' % (ACC, ico("loc", ACC), AMB, ico("heart", AMB), ico("sync", MUT, 13))
shots.append(page("01-prematch", "42", '%s Futbol' % ico("ball", ACC, 15), pre, ("Start", ACC, "#000")))

w, h, top = SIZES["42"]; ch = h - 48 - top; half = ch // 2
side = '''<div class="abs" style="left:6px;top:3px;width:%dpx;height:%dpx;border-radius:14px;border:2px solid %s;background:rgba(0,170,85,.25);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;font-size:16px;font-weight:bold">%sResume</div>
<div class="abs" style="left:%dpx;top:3px;width:%dpx;height:%dpx;border-radius:14px;border:2px solid %s;background:rgba(170,0,0,.35);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;font-size:16px;font-weight:bold">%sStop</div>
<div class="abs" style="left:6px;top:%dpx;width:%dpx;height:%dpx;border-radius:14px;border:1.5px solid %s;display:flex;flex-direction:column;align-items:center;justify-content:center">
 <div class="row" style="gap:6px"><span class="clock" style="font-size:34px;width:auto">21:40</span><span style="color:%s;font-size:14px;font-weight:bold">+00:09</span></div>
 <div class="row" style="gap:5px;font-size:15px;font-weight:bold">%s End 1st half</div></div>''' % (
    w // 2 - 9, half - 6, ACC, ico("play", ACC, 16), w // 2 + 3, w // 2 - 9, half - 6, BADT, ico("stop", BADT, 16),
    half + 3, w - 12, ch - half - 4, MUT, AMB, ico("whistle", "#fff", 15))
shots.append(page("09-sideline", "42", '%s Sideline' % ico("pause", "#fff", 13), side, ("On pitch", ACC, "#000")))

def tile(label, val, icon=""):
    return '<div style="padding:2px 4px"><div class="lbl row" style="gap:3px">%s%s</div><div class="val" style="font-size:16px;white-space:nowrap">%s</div></div>' % (icon, label, val)
brk = '''<div style="display:flex;flex-direction:column;justify-content:space-around;height:100%%;padding:0 10px">
<div class="clock" style="font-size:46px">08:41</div>
<div style="display:grid;grid-template-columns:1fr 1fr;gap:2px">%s%s%s%s</div></div>''' % (
    tile("Dist", "2.81 mi"), tile("Play", "41:02"), tile("avg", "148", ico("heart", BADT, 11)), tile("Sideline", "03:58"))
shots.append(page("10-halftime", "42", '<span style="color:%s">HALF TIME</span>' % AMB, brk, ("2nd half", ACC, "#000")))
ft = '''<div style="display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px;height:100%%">
<div class="row" style="gap:10px"><div class="pill" style="background:%s;font-size:30px;height:44px;border-radius:22px;min-width:64px">2</div>
<div class="pill" style="background:%s;font-size:30px;height:44px;border-radius:22px;min-width:64px">2</div></div>
<div class="clock" style="font-size:22px;color:%s">03:12</div></div>''' % (HOME, AWAY, MUT)
shots.append(page("11-fulltime", "42", "FULL TIME", ft, ("Options", ACC, "#000")))

def marks(seq):
    return '<div class="row" style="gap:3px;justify-content:center">' + "".join(
        ico("check", ACC, 11) if s else ico("x", BADT, 11) for s in seq) + "</div>"
so = '''<div class="abs" style="left:%dpx;top:4px;width:1px;height:%dpx;background:%s"></div>
<div class="abs" style="left:10px;top:%dpx;width:%dpx;height:1px;background:%s"></div>
<div class="abs" style="left:0;top:0;width:%dpx;height:%dpx;display:flex;flex-direction:column;align-items:center;justify-content:center"><div class="lbl" style="color:%s">Home</div><div class="clock" style="font-size:40px;color:%s">4</div></div>
<div class="abs" style="left:%dpx;top:0;width:%dpx;height:%dpx;display:flex;flex-direction:column;align-items:center;justify-content:center"><div class="lbl" style="color:%s">Away</div><div class="clock" style="font-size:40px;color:%s">3</div></div>
<div class="abs" style="left:%dpx;top:%dpx">%s</div><div class="abs" style="left:%dpx;top:%dpx">%s</div>
<div class="abs" style="left:0;top:%dpx;width:%dpx;height:%dpx;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px">%s%s</div>
<div class="abs" style="left:%dpx;top:%dpx;width:%dpx;height:%dpx;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px">%s%s</div>''' % (
    w // 2, ch - 8, DIM, half, w - 20, DIM, w // 2, half, HOME, HOME, w // 2, w // 2, half, AWAY, AWAY,
    w // 2 - 16, 4, ico("check", MUT, 12), w // 2 + 5, 4, ico("check", MUT, 12),
    half, w // 2, ch - half, marks([1, 1, 0, 1, 1]), ico("x", MUT, 12),
    w // 2, half, w // 2, ch - half, marks([1, 0, 1, 1]), ico("x", MUT, 12))
so += '<div class="abs lbl row" style="left:0;width:%dpx;top:%dpx;justify-content:center;gap:3px;background:#000;padding:1px 0">%s 1-1</div>' % (w, ch - 18, ico("ball", MUT, 11))
shots.append(page("12-shootout", "42", 'PENALTIES', so, ("End shootout", ACC, "#000")))

sm = '<div style="display:grid;grid-template-columns:1fr 1fr;gap:0 4px;padding:0 14px 0 10px;height:100%%;align-content:space-around">%s</div>' % "".join(
    tile(l, v) for l, v in [("Play", "78:40"), ("Sideline", "11:20"), ("Elapsed", "1:42:11"), ("Dist", "6.12 mi"),
                            ("HR", "148/183"), ("Max", "24.1 km/h"), ("Cal", "812"), ("", "")])
shots.append(page("13-summary0", "42", '%s <span style="color:%s">2</span> - <span style="color:%s">2</span>' % (ico("checkered", "#fff", 14), HOME, AWAY), sm, ("Options", ACC, "#000"), dots(3, 0)))

def lrow(icon, text, bg="#222", fg="#fff"):
    return '<div class="row" style="gap:8px;background:%s;color:%s;border-radius:12px;height:40px;padding:0 12px;margin:0 6px 5px;font-size:16px;font-weight:bold">%s%s</div>' % (bg, fg, icon, text)
sv = '<div style="padding-top:2px">%s%s%s</div>' % (
    lrow(ico("save", "#000"), "Save", ACC, "#000"), lrow(ico("trash", BADT), "Discard", "#222", BADT), lrow(ico("play", "#fff"), "Resume"))
shots.append(page("14-savemenu", "42", None, sv, None))

mm = '<div style="padding-top:2px"><div style="font-size:16px;font-weight:bold;padding:0 14px 6px">Half time?</div>%s%s%s</div>' % (
    lrow(ico("whistle"), "End 1st half"), lrow(ico("pause"), "Pause"), lrow(ico("checkered", BADT), "End match", "#222", BADT))
shots.append(page("15-half-prompt", "42", '<span style="font-size:20px;color:#fff;background:#333;border-radius:14px;padding:0 7px">×</span>', mm, None))
cf = '<div style="display:flex;flex-direction:column;justify-content:center;height:100%%;gap:16px"><div style="text-align:center;font-size:17px;font-weight:bold">Discard match?</div>%s</div>' % lrow("", '<span style="margin:auto;color:%s">Discard</span>' % BADT)
shots.append(page("16-confirm-discard", "42", '<span style="font-size:20px;color:#fff;background:#333;border-radius:14px;padding:0 7px">×</span>', cf, None))

goal = '''<div class="abs" style="left:0;top:0;width:%dpx;height:%dpx;background:#000;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:4px">
%s<div style="font-size:30px;font-weight:bold;color:%s">GOAL!</div><div class="clock" style="font-size:52px">3-1</div></div>''' % (w, h, ico("ball", HOME, 40), HOME)
shots.append(page("17-goal-flash", "42", None, "", None, goal, sys_time=False))
ht = '''<div class="abs" style="left:0;top:0;width:%dpx;height:%dpx;background:#000;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px">
%s<div style="font-size:28px;font-weight:bold;color:%s">HALF TIME</div><div class="clock" style="font-size:34px">45:00</div></div>''' % (w, h, ico("whistle", AMB, 40), AMB)
shots.append(page("18-halftime-banner", "42", None, "", None, ht, sys_time=False))
b0 = '<div style="opacity:1">' + pre + "</div>"
toast = '<div class="abs row" style="left:8px;top:%dpx;width:%dpx;height:44px;border-radius:22px;background:%s;color:#000;justify-content:center;gap:6px;font-size:17px;font-weight:bold">%sSaved</div>' % (top + 2, w - 16, ACC, ico("check", "#000", 16))
shots.append(page("19-toast-saved", "42", '%s Futbol' % ico("ball", ACC, 15), pre, ("Start", ACC, "#000"), toast))
err = '<div class="abs row" style="left:8px;top:%dpx;width:%dpx;height:44px;border-radius:22px;background:%s;color:#fff;justify-content:center;font-size:16px;font-weight:bold">Save failed</div>' % (top + 2, w - 16, BAD)
shots.append(page("20-toast-error", "42", None, sv, None, err))

subprocess.run(["montage"] + sorted(shots) + ["-tile", "5x", "-geometry", "+8+8", "-background", "#333",
               "-title", "", os.path.join(HERE, "contact-sheet.png")], check=False)
print("\n".join(sorted(os.path.basename(s) for s in shots)))
