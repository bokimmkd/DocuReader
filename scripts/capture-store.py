"""Store gallery. Uses only generated example files and a QA emulator."""
import subprocess, time, re, xml.etree.ElementTree as ET
from pathlib import Path
from PIL import Image

ROOT=Path('verification/android-print/release-smoke'); ROOT.mkdir(parents=True,exist_ok=True)
def adb(*args):
 return subprocess.check_output(['adb',*args],stderr=subprocess.STDOUT)
def dump():
 adb('shell','uiautomator','dump','/sdcard/window.xml')
 raw=adb('shell','cat','/sdcard/window.xml').decode(errors='replace')
 return ET.fromstring(raw[raw.index('<?xml'):])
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


from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill,Alignment
from reportlab.pdfgen.canvas import Canvas
from reportlab.lib.colors import HexColor
from docx import Document
from docx.shared import Pt,RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH

def samples():
 w=Workbook()
 sheet=w.active
 sheet.title='Spring orders'
 for a,b in zip('ABCD',[18,8,10,11]):sheet.column_dimensions[a].width=b
 sheet.merge_cells('A1:D1')
 sheet['A1']='STUDIO  /  SPRING ORDERS'
 sheet.append(['Product','Units','Price','Total'])
 for i,name in enumerate(['Sketchbook','Marker set','Ink pen','Travel bag','Brush set','Canvas','Color pencil','Paper roll','Desk pad','Photo paper','Watercolors','Portfolio','Notebook','Pastels','Frame','Soft eraser']):
  n=2+i%7;price=5+i%5*3
  sheet.append([name,n,price,n*price])
 sheet.append(['Subtotal','','',sum(c.value for c in sheet['D'][2:])])
 for i,row in enumerate(sheet,1):
  sheet.row_dimensions[i].height=36 if i==1 else 22
  for cell in row:
   cell.font=Font(name='Calibri',bold=i<=2 or i==19,color='FFFFFF' if i<=2 else '172D52',size=15 if i==1 else 13)
   cell.fill=PatternFill('solid',fgColor='152F61' if i==1 else '1565D8' if i==2 else 'C6F2E8' if i==19 else 'EAF3FF' if i%2 else 'FFFFFF')
   cell.alignment=Alignment(horizontal='left' if cell.column==1 else 'right',vertical='center')
   if i>2 and cell.column>=3 and cell.value:cell.number_format='$#,##0'
 w.create_sheet('Summer orders')['A1']='Summer orders'
 w.save('Studio-Orders.xlsx')
 doc=Document()
 def add(t,size,c='183255',bold=False):
  p=doc.add_paragraph()
  run=p.add_run(t);run.bold=bold;run.font.size=Pt(size);run.font.color.rgb=RGBColor.from_string(c)
 add('STUDIO    /    PROJECT BRIEF',18,'1565D8',True)
 add('The spring collection',34,'132D56',True)
 add('A launch plan for the new series of handmade prints and illustrated stationery.',19)
 add('01    Prepare the collection',21,'1565D8',True)
 add('Choose six prints for the first release. Photograph each one in natural daylight and select a detail shot for the catalog.',18)
 add('02    Plan the opening',21,'1565D8',True)
 add('Book the gallery for Saturday afternoon. Send invitations and share the preview with local shops.',18)
 add('03    After the launch',21,'1565D8',True)
 add('Review orders and schedule the next print run with the studio team.',18)
 doc.save('Project-Brief.docx')
 c=Canvas('Studio-Agreement.pdf',pagesize=(440,560))
 c.setFillColor(HexColor('#175FCE'));c.rect(0,544,440,16,fill=1,stroke=0)
 def line(y,t,sz=14,clr='#112E58',bold=False):
  c.setFont('Helvetica-Bold' if bold else 'Helvetica',sz);c.setFillColor(HexColor(clr));c.drawString(35,y,t)
 line(499,'NORTH STUDIO     /     CREATIVE SERVICES',13,'#1565D8',True)
 line(450,'Project agreement',33,bold=True)
 line(410,'Spring collection  /  Design and illustration',16)
 line(351,'Project scope',18,'#1565D8',True)
 line(321,'The studio will deliver six original illustrations')
 line(300,'and print-ready files for the spring collection.')
 line(254,'Approval',18,'#1565D8',True)
 line(224,'I approve the scope and delivery schedule.')
 c.setStrokeColor(HexColor('#6990C5'));c.line(35,114,385,114)
 line(91,'Client signature',13)
 line(38,'STUDIO   /   024',11,'#406798',True)
 c.showPage();c.save()
def push(name):
 adb('push',name,'/sdcard/Download/'+name)
 adb('shell','am','broadcast','-a','android.intent.action.MEDIA_SCANNER_SCAN_FILE','-d','file:///sdcard/Download/'+name)
def home():
 adb('shell','am','force-stop','com.blw.wreader')
 adb('shell','am','start','-W','-n','com.blw.wreader/com.blw.documentreader.MainActivity')
 await_node('Open document')
def main():
 samples()
 adb('install','-r','app/build/outputs/apk/qa/app-qa.apk')
 for name in ['Project-Brief.docx','Studio-Orders.xlsx','Studio-Agreement.pdf']:push(name)
 for name,tag in [('Studio-Orders.xlsx','sheet'),('Studio-Agreement.pdf','pdf'),('Project-Brief.docx','word')]:
  try:
   home();open_file(name)
   if tag=='pdf':
    await_node('Share options');time.sleep(1);capture(tag)
    tap('Share options');tap('Sign PDF');tap('Blue')
    node=await_node('Draw signature here')
    a,b,c,d=map(int,re.findall(r'\d+',node.get('bounds','')))
    pts=[(.12,.57),(.16,.47),(.22,.29),(.26,.22),(.29,.24),(.28,.38),(.24,.6),(.22,.72),(.24,.74),(.29,.59),(.4,.22),(.36,.43),(.32,.62),(.33,.68),(.38,.63),(.47,.39),(.53,.19),(.54,.26),(.48,.51),(.45,.62),(.48,.61),(.55,.46),(.58,.44),(.56,.54),(.54,.6),(.57,.6),(.64,.45),(.62,.58),(.69,.46),(.69,.55),(.76,.49),(.81,.49),(.86,.51)]
    def stroke(points):
     commands=[]
     for j,(x,y) in enumerate(points):
      action='DOWN' if j==0 else 'UP' if j==len(points)-1 else 'MOVE'
      commands.append('input motionevent %s %d %d'%(action,int(a+x*(c-a)),int(b+y*(d-b))))
     adb('shell','; '.join(commands))
    stroke(pts);stroke([(.23,.8),(.43,.72),(.69,.66),(.87,.65)])
    await_node('Place signature',enabled=True);capture('ink')
    tap('Place signature');await_node('Signature placement preview');time.sleep(.8);capture('placed')
   else:
    await_node('Print',enabled=True);time.sleep(2);capture(tag)
    tap('Convert to PDF');await_node('Save PDF');time.sleep(.6);capture(tag+'-convert')
    tap('Save PDF');time.sleep(6);capture(tag+'-save')
    if match('Save') is not None:tap('Save')
    elif match('SAVE') is not None:tap('SAVE')
    await_node('PDF saved',timeout=10);capture(tag+'-done')
  except Exception as ex:
   print(ex);capture(tag+'-end')
 home();capture('home')
 tap('Tools');time.sleep(1);capture('tools')
main()
