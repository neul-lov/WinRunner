"""emoji-font.py <Twemoji.Mozilla.ttf v0.7.0> <out>: also joins emoji sequences whose U+FE0F has been removed.
Chromium removes it before it looks at the font, so "1 FE0F 20E3" came out empty and the rainbow flag in two pieces."""
import copy,sys
from fontTools.ttLib import TTFont
f=TTFont(sys.argv[1]); vs=f.getBestCmap()[0xFE0F]; n=0
for lookup in f["GSUB"].table.LookupList.Lookup:
    for t in lookup.SubTable:
        t=getattr(t,"ExtSubTable",t)
        if t.LookupType!=4: continue
        for first,ligs in t.ligatures.items():
            have={tuple(l.Component) for l in ligs}
            for l in list(ligs):
                c=[g for g in l.Component if g!=vs]
                if len(c)<len(l.Component) and c and tuple(c) not in have:
                    k=copy.copy(l); k.Component=c; k.CompCount=len(c)+1; ligs.append(k); have.add(tuple(c)); n+=1
            ligs.sort(key=lambda l:-len(l.Component))
# The digits, # and * of this font are empty, so text set in "Segoe UI Emoji" lost them. Reuse the shapes on the keycaps.
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.boundsPen import BoundsPen
gs=f.getGlyphSet(); colr=f["COLR"].ColorLayers; cmap=f.getBestCmap(); em=f["head"].unitsPerEm; new={}
lig={k:v for k,v in ((c,"u%x_fe0f_20e3"%ord(c)) for c in "0123456789#*") if v in colr}
def draw(gl,pen):
    for g in gl: gs[g].draw(pen)
def box(gl): b=BoundsPen(gs); draw(gl,b); return b.bounds
top={c:[l.name for l in colr[v][1:]] for c,v in lig.items()}; b0=box(top["0"]); k=.7*em/(b0[3]-b0[1])
for c,g in top.items():
    b=box(g); pen=TTGlyphPen(None); draw(g,TransformPen(pen,(k,0,0,k,.05*em-b[0]*k,-b0[1]*k)))
    new[cmap[ord(c)]]=(pen.glyph(),round((b[2]-b[0])*k+.1*em))
for g,(o,w) in new.items(): f["glyf"][g]=o; f["hmtx"][g]=(w,round(.05*em))
print(len(new),"digits")
for r in f["name"].names:
    if r.nameID==5: r.string="Version 0.7.0; WinRunner: sequences without U+FE0F and digits added"
f.save(sys.argv[2]); print(n)
