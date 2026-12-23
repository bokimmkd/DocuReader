"""Build a static, offline PDF emoji font and keep the original UTF-16 in ToUnicode."""
import hashlib
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

source, root = map(Path, sys.argv[1:])
if hashlib.sha256(source.read_bytes()).hexdigest() != 'de6c18832938afc99caf132b39d6a30a19bac7f2e812e28db2535b4608d27551':
    raise ValueError("Review the Noto Emoji version before changing the font hash")
font = instantiateVariableFont(TTFont(source), {"wght": 400})
opts = subset.Options()
opts.layout_features = []
sub = subset.Subsetter(options=opts)
sub.populate(unicodes=[32,*range(0x1F000,0x1FB00)])
sub.subset(font)
# jsPDF 4.2.1 addresses glyphs by one UTF-16 code unit. Restrict aliases to
# this one derived font. They are never accepted as input document text.
original = font.getBestCmap()
aliases = {cp-0x1F000+0xE000:g for cp,g in original.items() if 0x1F000<=cp<0x1FB00}
if not {0xE642,0xE44D}.issubset(aliases):
    raise ValueError("Missing emoji glyphs")
if 32 in original:
    aliases[32]=original[32]
from fontTools.ttLib.tables._c_m_a_p import CmapSubtable
table = CmapSubtable.newSubtable(4)
table.platformID, table.platEncID, table.language, table.cmap = 3, 1, 0, aliases
font['cmap'].tables = [table]
for entry in font['name'].names:
    value={1:'WReaderEmoji',2:'Regular',3:'WReaderEmoji-Regular',4:'WReaderEmoji Regular',6:'WReaderEmoji-Regular'}.get(entry.nameID)
    if value:
        entry.string=value.encode(entry.getEncoding())
font.save(root/'fonts'/'WReaderEmoji-Regular.ttf')
# Preserve both UTF-16 units for non-BMP values in the PDF character map.
# Fail the build if the pinned jsPDF encoder changes.
js=root/'jspdf.umd.min.js'
code=js.read_text(encoding='utf-8')
old='i=("0000"+t[e].toString(16)).slice(-4)'
if code.count(old)!=1:
    raise ValueError("Check the pinned jsPDF ToUnicode writer")
code=code.replace(old, 'i=t[e]>65535?t[e].toString(16):("0000"+t[e].toString(16)).slice(-4)')
js.write_text(code,encoding='utf-8')
