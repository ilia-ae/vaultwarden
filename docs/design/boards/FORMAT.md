# How to write one artboard (.dc.html) for the design canvas

Each artboard = ONE self-contained file `project/<Name>.dc.html` (name: letters/digits/_/./-, no spaces, unique stem).
Root element FIXED at the device size (w×h px) for device screens. Shape:

```html
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Short screen name</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&amp;family=JetBrains+Mono:wght@500;600;700&amp;display=swap" rel="stylesheet">
<style>
body{margin:0}
button,input{font:inherit}
</style>
</helmet>
<div style="width: 402px; height: 874px; position: relative; overflow: hidden; background: #0B0C10; color: #F2F3F7; font-family: Inter, -apple-system, system-ui, sans-serif">
  ... screen markup ...
</div>
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{"$preview":{"width":402,"height":874}}'>
class Component extends DCLogic {
renderVals() {
return {};
}
}
</script>
</body>
</html>
```

Rules that fail silently if broken:
- Keep `<script src="./support.js"></script>` exactly. Close every non-void element, quote every attribute.
- Static design: all copy as literal markup; colors inline in `style="…"`; `<helmet><style>` only for page basics (≤25 lines besides the font link).
- Layout with flex/grid + gap. No fixed heights on text containers (except the root and deliberate device regions).
- `{{hole}}` only if you return it from renderVals (avoid; static is fine). Never expressions in holes.
- No network except the Google Fonts css2 link above. No images/data URIs; icons = inline stroke `<svg>` (aria-hidden="true" when decorative). Never emoji.
- No iframes. No script-built UI. No fake device chrome beyond what the brief specifies (draw the system status area only where the brief says: e.g. the Duo vertical system bar with time/battery as a simple block).
- Accessibility as drawn: real `<button>`, `<input>`+`<label>`; icon-only buttons have aria-label; text contrast ≥4.5:1 (3:1 for ≥24px); touch targets ≥44px.
- Keep each file lean (~8–14k chars). Over-tall content is a fault: add up heights before finishing (text lines × line-height + paddings + gaps) and make sure everything fits the root w×h.
- Fonts in the canvas: Inter stands in for SF Pro (the app uses the system font), JetBrains Mono for monospace (bundled in the app).

Device sizes (CSS px = iOS points):
- iPhone (reference phone): 402×874 (status bar top ~54pt incl. Dynamic Island; home indicator bottom 34).
- iPhone Duo OUTER (folded), portrait: window 466×678; system vertical bar on the RIGHT, ~91pt wide (time + battery at its top, camera at very top-right ~52pt circle) — app content gets ~375pt; no top inset; bottom inset ~21.
- iPhone Duo INNER (unfolded), landscape: 951×669; fold (seam) vertical at x≈475 (keep ±20 clear of controls); system vertical bar ~84pt on one side (right) with time/battery at top.
- iPhone Duo INNER, portrait: 669×951; fold horizontal at y≈475 (keep ±20 clear of controls); status at top ~40.
- iPhone Duo tabletop (half-open, inner portrait used as laptop): same 669×951, top half = viewing, bottom half = controls.
