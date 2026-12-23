"""Black-box checks of an APK built from the actual release AAB. No app/test code linking."""
import subprocess, time, re, xml.etree.ElementTree as ET
from pathlib import Path
from PIL import Image

ROOT=Path('verification/android-print/release-smoke'); ROOT.mkdir(parents=True,exist_ok=True)
def adb(*args):
 return subprocess.check_output(['adb',*args],stderr=subprocess.STDOUT)
def dump():
 # Retry the observation only. Never replay taps or accept stale trees.
 for attempt in range(3):
  try:
   adb('shell','rm','-f','/sdcard/window.xml')
   adb('shell','uiautomator','dump','/sdcard/window.xml')
   raw=adb('shell','cat','/sdcard/window.xml').decode(errors='replace')
   return ET.fromstring(raw[raw.index('<?xml'):])
  except (subprocess.CalledProcessError,ValueError,ET.ParseError):
   if attempt==2: raise
   time.sleep(.7)
def match(value):
 tree=dump()
 return next((n for n in tree.iter('node') if value in (n.get('text'),n.get('content-desc'))),None)
def await_node(value,timeout=20,enabled=False):
 end=time.monotonic()+timeout
 while time.monotonic()<end:
  node=match(value)
  if node is not None and (not enabled or node.get("enabled")=="true"):return node
  time.sleep(.4)
 raise AssertionError('Release UI missing: '+value)
def await_text(fragment,timeout=20):
 end=time.monotonic()+timeout;attempts=0
 while time.monotonic()<end:
  if any(fragment in n.get('text','') for n in dump().iter('node')):return
  attempts+=1
  # Chromium can omit visible heading nodes after a local HTML/theme reload.
  # Verify actual pixels instead of treating that incomplete accessibility tree as blank content.
  if attempts>=2:
   shot=ROOT/('content-'+fragment+'.png');shot.write_bytes(adb('exec-out','screencap','-p'))
   visible=subprocess.check_output(['tesseract',str(shot),'stdout','--psm','11'],stderr=subprocess.DEVNULL).decode(errors='replace')
   (ROOT/('content-'+fragment+'.txt')).write_text(visible)
   clean=lambda value:re.sub('[^A-Z0-9]','',value.upper())
   if clean(fragment) in clean(visible):return
  time.sleep(.4)
 raise AssertionError('Release document content missing: '+fragment)
def await_office_pixels(marker,name,timeout=30):
 # Accessibility text can exist even when WebView paints a blank frame.
 end=time.monotonic()+timeout
 clean=lambda value:re.sub('[^A-Z0-9]','',value.upper())
 while time.monotonic()<end:
  capture(name)
  shot=ROOT/(name+'.png')
  visible=subprocess.check_output(['tesseract',str(shot),'stdout','--psm','11'],stderr=subprocess.DEVNULL).decode(errors='replace')
  (ROOT/(name+'-pixels.txt')).write_text(visible)
  if clean(marker) in clean(visible):return
  time.sleep(1)
 raise AssertionError('Release Office document was not painted: '+marker)

def menu_item(value):
 for _ in range(3):
  tree=dump()
  if any(value in (n.get('text'),n.get('content-desc')) for n in tree.iter('node')):return
  scrolls=[n for n in tree.iter('node') if n.get('scrollable')=='true']
  assert scrolls,'No scrollable category menu'
  a,b,c,d=[int(x) for x in re.findall(r'\d+',scrolls[-1].get('bounds',''))]
  adb('shell','input','swipe',str((a+c)//2),str(d-25),str((a+c)//2),str(b+25),'400')
 await_node(value)
def tap(value):
 node=await_node(value); bounds=[int(n) for n in re.findall(r'\d+',node.get('bounds',''))]
 assert len(bounds)==4,(value,bounds)
 adb('shell','input','tap',str((bounds[0]+bounds[2])//2),str((bounds[1]+bounds[3])//2))
def capture(name,require_blue=False):
 out=ROOT/(name+'.png');out.write_bytes(adb('exec-out','screencap','-p'))
 if require_blue:
  im=Image.open(out).convert('RGB');n=sum(1 for y in range(0,im.height,4) for x in range(0,im.width,4) if (lambda c:c[2]>150 and c[2]>c[0]+60 and c[2]>c[1]+40)(im.getpixel((x,y))))
  assert n>500,(name,'blank frame',n)
def open_file(name,control='Open document'):
 tap(control);await_node('Show roots');tap('Search')
 end=time.monotonic()+15
 while time.monotonic()<end:
  field=next((n for n in dump().iter('node') if n.get('resource-id')=='com.google.android.documentsui:id/search_src_text'),None)
  if field is not None:break
 else:raise AssertionError('System picker search field missing')
 adb('shell','input','keycombination','113','29') # Ctrl+A, including a restored search query.
 adb('shell','input','text',name);adb('shell','input','keyevent','KEYCODE_ENTER')
 end=time.monotonic()+30
 while time.monotonic()<end:
  # DocumentsUI exposes image-grid tiles by accessible filename + metadata,
  # while document-list rows expose android:id/title. Never select the query field.
  node=next((n for n in dump().iter('node') if
   (n.get('resource-id')=='android:id/title' and n.get('text')==name) or
   (n.get('package')=='com.google.android.documentsui' and n.get('content-desc','').startswith(name+', '))),None)
  if node is not None:
   a,b,c,d=[int(x) for x in re.findall(r'\d+',node.get('bounds',''))]
   if c>a and d>b:
    adb('shell','input','tap',str((a+c)//2),str((b+d)//2));return
  time.sleep(.4)
 raise AssertionError('Test fixture missing in system picker search: '+name)

def main():
 # QA is the only networked test and uses Google demo ad IDs. Isolate the release APK.
 assert adb('shell','getprop','ro.kernel.qemu').strip()==b'1'
 adb('shell','cmd','connectivity','airplane-mode','enable')
 adb('shell','svc','wifi','disable')
 adb('shell','svc','data','disable')
 time.sleep(3)
 assert adb('shell','settings','get','global','airplane_mode_on').strip()==b'1'
 assert b'default via' not in adb('shell','ip','route','show','table','all')
 if b'package:com.blw.wreader' in adb('shell','pm','list','packages','com.blw.wreader'):adb('uninstall','com.blw.wreader')
 adb('install','-r','verification/release-universal.apk')
 component='com.blw.wreader/com.blw.documentreader.MainActivity'
 for i in range(3):
  adb('shell','am','force-stop','com.blw.wreader')
  adb('shell','am','start','-W','-n',component)
  await_node('Open document');time.sleep(.5);capture('startup-'+str(i),True)
  adb('shell','input','keyevent','KEYCODE_HOME');adb('shell','am','start','-W','-n',component)
  await_node('Open document');capture('resume-'+str(i),True)
 
 assets=Path('app/src/androidTest/assets')
 for source,name in [('sample.epub','release-book.epub'),('word.docx','release-word.docx'),('excel.xlsx','release-sheet.xlsx'),('picture.png','release-image.png')]:
  p=assets/source
  if p.exists():
   adb('push',str(p),'/sdcard/Download/'+name)
   adb('shell','am','broadcast','-a','android.intent.action.MEDIA_SCANNER_SCAN_FILE','-d','file:///sdcard/Download/'+name)
  else:raise AssertionError('Missing fixture '+source)
 
 open_file('release-book.epub');tap('Book mode');await_node('Aa');tap('Aa');tap('Sepia');tap('Done');await_text('EPUB_START');capture('book-sepia')
 adb('shell','input','keyevent','KEYCODE_BACK');await_node('Open document')
 for name in ['release-word.docx','release-sheet.xlsx','release-image.png']:
  open_file(name);await_node('Print',enabled=True)
  if name.endswith('.docx'):await_office_pixels('WORD_START','release-word')
  if name.endswith('.xlsx'):await_office_pixels('EXCEL_START','release-sheet')
  capture(name.split('.')[0],name.endswith('.png'));adb('shell','input','keyevent','KEYCODE_BACK');await_node('Open document')
 # Check signing through the optimized release, including the placement surface.
 pdfs=sorted(Path('verification/android-print/workflow-qa').glob('signature-*.pdf'))
 assert pdfs,'Missing validated signature PDF fixture'
 adb('push',str(pdfs[0]),'/sdcard/Download/release-signature.pdf')
 adb('shell','am','broadcast','-a','android.intent.action.MEDIA_SCANNER_SCAN_FILE','-d','file:///sdcard/Download/release-signature.pdf')
 open_file('release-signature.pdf');await_node('Share options');tap('Share options');tap('Sign PDF')
 tap('Blue');node=await_node('Draw signature here');a,b,c,d=[int(x) for x in re.findall(r'\d+',node.get('bounds',''))]
 adb('shell','input','swipe',str(a+40),str((b+d)//2),str(c-40),str((b+d)//2-30),'600')
 await_node('Place signature',enabled=True);capture('signature-drawing');tap('Place signature')
 await_node('Signature placement preview');capture('signature-placement');await_node('Save signed copy',enabled=True)
 tap('Draw new signature')
 # Use an existing PNG through the actual release picker; drawing colors must not tint it.
 image_path=ROOT/'import-ink.png'
 ink=Image.new('RGBA',(160,60),(0,0,0,0))
 for y in range(10,50):
  for x in range(10,150):ink.putpixel((x,y),(210,20,25,255) if x<80 else (20,50,210,255))
 ink.save(image_path)
 adb('push',str(image_path),'/sdcard/Download/import-ink.png')
 adb('shell','am','broadcast','-a','android.intent.action.MEDIA_SCANNER_SCAN_FILE','-d','file:///sdcard/Download/import-ink.png')
 menu_item('Import PNG / JPG');open_file('import-ink.png','Import PNG / JPG')
 await_node('Signature placement preview');capture('signature-imported-png');await_node('Export PNG',enabled=True)
 imported=Image.open(ROOT/'signature-imported-png.png').convert('RGB')
 red=sum(1 for r,g,b in imported.getdata() if r>170 and g<70 and b<80)
 assert red>100,('Imported PNG was recolored or missing',red)
 tap('Cancel');await_node('Share options');tap('Back');await_node('Open document')
 # Bring the image back to the top of Recent for the existing promotion test.
 open_file('release-image.png');await_node('Print',enabled=True);adb('shell','input','keyevent','KEYCODE_BACK');await_node('Open document')
 tap('Library');tap('Recent');await_node('release-image.png');tap('Document actions');tap('Save to Library');await_text('Saved privately');capture('saved-library')
 tap('Document actions');tap('Save to device');await_text('Saved 1 of 1 to Downloads/WReader');capture('device-save');tap('Done')
 assert adb('exec-out','cat','/sdcard/Download/WReader/release-image.png')==(assets/'picture.png').read_bytes()
 tap('Document actions');tap('Save to device');await_node('File already exists');capture('duplicate-cancel');tap('Cancel')
 await_node('Document actions')
 assert adb('exec-out','cat','/sdcard/Download/WReader/release-image.png')==(assets/'picture.png').read_bytes()
 assert b'release-image (1).png' not in adb('shell','ls','/sdcard/Download/WReader')
 tap('Document actions');tap('Rename');tap('Uncategorized');menu_item('New category');capture('category-menu');adb('shell','input','keyevent','KEYCODE_BACK');tap('Cancel')
 tap('Document actions');tap('Remove from Library');tap('Remove');tap('Undo');await_node('release-image.png');capture('library-removal-undo')
 # Match the reported phone's full logical viewport. The app manages the
 # actual banner slot; subtracting another banner from the display double-counts it.
 adb('shell','wm','size','1080x2340')
 adb('shell','wm','density','450')
 try:
  tap('Tools')
  tap('Scan with ScanCabinet')
  await_node('Get ScanCabinet')
  tap('Cancel')
  await_node('Convert to PDF')
  tap('Settings')
  await_node('Restore Purchase')
  # The additional Settings actions make this a scrollable screen.
  # Reveal the footer within the content viewport, above the ad and navigation.
  for _ in range(5):
   tree=dump()
   scroll=next((n for n in tree.iter('node') if n.get('scrollable')=='true'),None)
   if scroll is None:break
   a,b,c,d=[int(x) for x in re.findall(r'\d+',scroll.get('bounds',''))]
   adb('shell','input','swipe',str((a+c)//2),str(d-30),str((a+c)//2),str(b+30),'400')
  nav=await_node('Home')
  nav_top=int(re.findall(r'\d+',nav.get('bounds',''))[1])
  deadline=time.monotonic()+25
  while time.monotonic()<deadline:
   time.sleep(2)
   capture('compact-settings')
   with Image.open(ROOT/'compact-settings.png') as im:
    assert im.size==(1080,2340), im.size
    bottom=im.crop((0,im.height//2,im.width,nav_top))
    bottom.save(ROOT/'settings-footer.png')
   text=subprocess.check_output(['tesseract',str(ROOT/'settings-footer.png'),'stdout','--psm','11'],stderr=subprocess.DEVNULL).decode()
   if re.search(r'W\s*Reader.*English',text,re.IGNORECASE):break
  else:raise AssertionError('Settings version footer is not visible above navigation in screenshot: '+text)
 finally:
  adb('shell','wm','size','reset')
  adb('shell','wm','density','reset')
 # Confirm that the short landscape header, filters and document list coexist.
 adb('shell','wm','user-rotation','lock','1')
 try:
  time.sleep(2)
  tap('Home')
  await_node('Open document')
  capture('landscape-home')
  tap('Library')
  await_node('Search and filters')
  tap('Recent')
  await_node('release-image.png')
  await_node('W Reader')
  capture('landscape-library')
  with Image.open(ROOT/'landscape-library.png') as im:
   assert im.width > im.height
  tap('Search and filters')
  await_node('Reset')
  capture('landscape-filters')
  adb('shell','input','keyevent','KEYCODE_BACK')
  await_node('release-image.png')
  tap('Tools')
  await_node('Convert to PDF')
  capture('landscape-tools')
  tap('Settings')
  await_node('Appearance')
  capture('landscape-settings')
 finally:
  adb('shell','wm','user-rotation','lock','0')
 print('PASS: actual release-AAB APK cold start/resume pixels, EPUB appearance, Word/Excel/image reader controls and Library removal/Undo.')

try:
 main()
except Exception:
 capture('failure')
 try:
  adb('shell','uiautomator','dump','/sdcard/window.xml')
  (ROOT/'failure.xml').write_bytes(adb('shell','cat','/sdcard/window.xml'))
  (ROOT/'failure-logcat.txt').write_bytes(adb('logcat','-d'))
 except Exception:pass
 raise
