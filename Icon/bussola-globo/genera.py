"""Scrive Bussola.icon: sfera retinata come il sito di Pathfinder, griglia e ago lisci."""
import json, math, pathlib
DOC = pathlib.Path(__file__).parent / "Bussola.icon"; ASSETS = DOC / "Assets"; ASSETS.mkdir(parents=True, exist_ok=True)
C, R = 512, 372           # centro e raggio del globo
CELLA = 16                # lato di un punto del dither
ASSE = 30                 # inclinazione dell'asse terrestre, che e anche l'ago
BAYER = [[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]]          # la stessa matrice del sito
TONI = ["#140700", "#4A1D04", "#A8480A", "#FF7A1A", "#FFA04D"]   # intorno all'accento #ff7a1a

def svg(nome, corpo):
    (ASSETS / f"{nome}.svg").write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">{corpo}</svg>\n')

def dither(luce, toni):
    """Un tracciato per tono; le celle vicine in riga si uniscono."""
    n = 1024 // CELLA; per_tono = {}
    for j in range(n):
        riga = []
        for i in range(n):
            v = luce((i+.5)*CELLA, (j+.5)*CELLA)
            if v is None: riga.append(0); continue
            v = max(0, min(.9999, v)) * (len(toni)-1)
            riga.append(int(v) + (v % 1 > (BAYER[j%4][i%4]+.5)/16))
        i = 0
        while i < n:
            k = i
            while k < n and riga[k] == riga[i]: k += 1
            if riga[i]: per_tono.setdefault(riga[i], []).append(f"M{i*CELLA} {j*CELLA}h{(k-i)*CELLA}v{CELLA}h{(i-k)*CELLA}z")
            i = k
    return "".join(f'<path fill="{toni[t]}" d="{"".join(p)}"/>' for t, p in sorted(per_tono.items()))

L = (0.52, -0.60, 0.61)   # luce dall'alto a destra
def luce_sfera(x, y):
    a, b = (x-C)/R, (y-C)/R; q = a*a + b*b
    if q > 1.12: return None
    d = a*L[0] + b*L[1] + math.sqrt(max(0, 1-q))*L[2]
    return max(0, d)**1.25 * 1.0 + .03
svg("sfera", f'<defs><clipPath id="c"><circle cx="{C}" cy="{C}" r="{R}"/></clipPath></defs><circle cx="{C}" cy="{C}" r="{R}" fill="{TONI[0]}"/><g clip-path="url(#c)">{dither(luce_sfera, TONI)}</g>')

def luce_fondo(x, y): return max(0, (y-560)/464)**1.3 * .9
svg("fondo", dither(luce_fondo, ["#000", "#5A2405"]))

S = 18                    # spessore del bordo; le linee interne sono piu sottili
g = f'<circle cx="{C}" cy="{C}" r="{R-S/2}"/>'
g += f'<g stroke-width="13" stroke-opacity=".8"><ellipse cx="{C}" cy="{C}" rx="{R*.56:.0f}" ry="{R-S/2}"/>'
for k in (-.5, 0, .5):
    h = math.sqrt(1-k*k)*(R-S/2); g += f'<path d="M{C-h:.1f} {C+k*R:.1f}H{C+h:.1f}"/>'
svg("griglia", f'<g transform="rotate({ASSE} {C} {C})" fill="none" stroke="#FFDCBD" stroke-width="{S}">{g}</g></g>')

LU, LA = 322, 108          # mezza lunghezza e mezza larghezza dell'ago
def meta(nome, segno, colore):
    svg(nome, f'<path transform="rotate({ASSE} {C} {C})" fill="{colore}" stroke="{colore}" stroke-width="14" stroke-linejoin="round" d="M{C-LA} {C-segno*7}L{C} {C-segno*LU}L{C+LA} {C-segno*7}Z"/>')
meta("ago-nord", 1, "#FFFFFF"); meta("ago-sud", -1, "#FF8A2E")

def livello(n, vetro=True): return {"glass": vetro, "image-name": n + ".svg", "name": n}
def gruppo(nome, livelli, ombra, trasl, sfoca=None):
    return {**({"blur-material": sfoca} if sfoca else {}), "name": nome, "layers": livelli, "shadow": {"kind": "neutral" if ombra else "none", "opacity": ombra or .5},
            "specular": True, "translucency": {"enabled": trasl > 0, "value": trasl or .5}}
json.dump({"fill-specializations": [
    {"value": {"linear-gradient": ["srgb:0.10,0.10,0.11,1", "srgb:0,0,0,1"]}},
    {"appearance": "dark", "value": {"linear-gradient": ["srgb:0.04,0.04,0.045,1", "srgb:0,0,0,1"]}}],
  "groups": [gruppo("Ago", [livello("ago-nord"), livello("ago-sud")], .8, .75, .1),
             gruppo("Griglia", [livello("griglia")], .5, .4),
             gruppo("Sfera", [livello("sfera")], .6, 0),
             gruppo("Fondo", [livello("fondo", False)], 0, 0)],
  "supported-platforms": {"squares": ["macOS"]}}, open(DOC / "icon.json", "w"), indent=2)
