from pathlib import Path
from docx import Document
from openpyxl import Workbook
from PIL import Image
root=Path('app/src/androidTest/assets');root.mkdir(parents=True,exist_ok=True)
im=Image.new('RGB',(80,40),'#087cdb'); im.save(root/'sample.png')
doc=Document();doc.add_heading('WORD_START Кирилица',0)
doc.add_picture(str(root/'sample.png'))
t=doc.add_table(rows=3,cols=2);t.style='Table Grid'
for i,row in enumerate(t.rows):
    row.cells[0].text='Cell '+str(i);row.cells[1].text='Табела '+str(i)
for i in range(35):doc.add_paragraph('Word content '+str(i)+' with Unicode: Македонски текст')
doc.add_paragraph('Math ∈ ∉ ∪ ∩ ⊂ ≤ ≥ ℕ π Ω ∞');doc.add_page_break();doc.add_paragraph('WORD_END Крај')
doc.save(root/'word.docx')
wb=Workbook();ws=wb.active;ws.title='Invoices'
ws.append(['EXCEL_START','Qty','Price','Total','Status','Кирилица'])
for i in range(2,151):ws.append(['Item '+str(i),i,2.50,i*2.50,'Paid','Табела'])
ws['A150']='EXCEL_END';ws['C2'].number_format='$0.00'
for col in 'ABCDEF':ws.column_dimensions[col].width=16
wb.create_sheet('Do not print')['A1']='OTHER_SHEET_NOT_SELECTED'
wb.create_sheet('Too large')['A5001']='TRUNCATED_END'
wb.save(root/'excel.xlsx')
# Regression: a real wide invoice-like worksheet must fit all 12 columns
# in both portrait and landscape PDFs without falling back to Print.
wide=Workbook(); invoice=wide.active; invoice.title='Wide invoice'
from openpyxl.utils import get_column_letter
for col in range(1,13):
    letter=get_column_letter(col)
    invoice.column_dimensions[letter].width=21
    invoice.cell(1,col,'WIDE_START' if col==1 else ('COL_12_LAST' if col==12 else 'COLUMN_'+str(col)))
for row in range(2,37):
    for col in range(1,13):
        invoice.cell(row,col,'R'+str(row)+'C'+str(col))
invoice['A37']='WIDE_END'
wide.save(root/'wide-excel.xlsx')
# Unequal columns and merged invoice headers reproduce the layout lost when
# print CSS hid the only row carrying worksheet column widths.
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.drawing.image import Image as SheetImage
invoice_book=Workbook(); invoice=invoice_book.active; invoice.title='Invoice'
widths=[6,18,32,22,15,9,14,16,10,12,12,17]
for col,width in enumerate(widths,1):invoice.column_dimensions[get_column_letter(col)].width=width
invoice.merge_cells('A1:F1');invoice['A1']='INVOICE_LAYOUT_START';invoice['A1'].font=Font(size=18,bold=True)
invoice.merge_cells('G1:L1');invoice['G1']='INVOICE'
invoice.merge_cells('A3:E3');invoice['A3']='Bill to: Example customer'
invoice.merge_cells('F3:H3');invoice['F3']='Invoice number 2026-001'
invoice.merge_cells('I3:L3');invoice['I3']='Date 2026-11-01'
headers=['NO','ITEM','MODEL','DESCRIPTION','PAGE YIELD','QTY','UNIT PRICE','AMOUNT','CTN QTY','TOTAL CTN','SIZE','RIGHTMOST_CBM']
for col,value in enumerate(headers,1):
    c=invoice.cell(6,col,value);c.font=Font(color='FFFFFF',bold=True);c.fill=PatternFill('solid',fgColor='315A80')
for row in range(7,39):
    values=[row-6,'Toner cartridge','Model-'+str(row)+'-Premium','Compatible toner','1500 pages',100,'2.62','262.00',20,5,'0.0134','END_'+str(row)]
    for col,value in enumerate(values,1):invoice.cell(row,col,value)
    invoice.row_dimensions[row].height=20
invoice.merge_cells('A39:E39');invoice['A39']='SUBTOTAL';invoice['H39']='8384.00';invoice['L39']='TOTAL_RIGHT'
invoice.merge_cells('A41:B41');invoice['A41']='Maintenance kit'
pic=SheetImage(root/'sample.png');invoice.add_image(pic,'C41');invoice.row_dimensions[41].height=50
invoice.merge_cells('A43:L43');invoice['A43']='INVOICE_LAYOUT_END'
invoice_book.save(root/'layout-invoice.xlsx')
(root/'text.txt').write_text('TXT_START <tag> Кирилица\n'+'\n'.join('Line '+str(i)+' Македонски текст' for i in range(150))+'\nMath ∈ ∉ ∪ ∩ ⊂ ≤ ≥ ℕ π Ω ∞\nTXT_END Крај',encoding='utf-8')
print('Print fixtures created')

# Valid namespaced workbook with cached formula values and hidden content.
from zipfile import ZipFile, ZIP_DEFLATED
from xml.etree import ElementTree as ET
book=Workbook()
book.active.title='Internal'
book.active['A1']='PRIVATE_SHEET'
book.active.sheet_state='veryHidden'
sheet=book.create_sheet('Customer')
book.active=1
sheet['A1']='=1/4'
sheet['A2']='=1-1'
sheet['A1'].number_format=sheet['A2'].number_format='0%'
sheet['B1']='PRIVATE_COLUMN'
sheet.column_dimensions['B'].hidden=True
sheet['A3']='PRIVATE_ROW'
sheet.row_dimensions[3].hidden=True
sheet['B4']='PRIVATE_MERGE'
sheet.merge_cells('B4:C4')
sheet['A801']='VISIBLE_END'
book.save(root/'mixed-base.xlsx')
ns='{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'
with ZipFile(root/'mixed-base.xlsx') as source, ZipFile(root/'mixed.xlsx','w',ZIP_DEFLATED) as target:
    for name in source.namelist():
        data=source.read(name)
        if name in ('xl/workbook.xml','xl/worksheets/sheet2.xml'):
            xml=ET.fromstring(data)
            if name.endswith('sheet2.xml'):
                for cell in xml.iter(ns+'c'):
                    if cell.get('r') in ('A1','A2'):
                        cell.find(ns+'v').text='0.25' if cell.get('r')=='A1' else '0'
            data=ET.tostring(xml,encoding='utf-8')
        target.writestr(name,data)
(root/'mixed-base.xlsx').unlink()

# Dense, text-only grid with merged headings and a legacy font check mark.
# Synthetic identifiers keep all tests independent of user spreadsheets.
grid_book = Workbook()
grid = grid_book.active
for start, end in [(1, 4), (5, 11), (12, 17), (18, 25), (26, 30)]:
    grid.merge_cells(start_row=1, end_row=1, start_column=start, end_column=end)
    grid.cell(1, start, f"GROUP_{start}").font = Font(bold=True)
for column in range(1, 31):
    grid.column_dimensions[get_column_letter(column)].width = 15 if column == 2 else 11
    grid.cell(2, column, f"Field\n{column}").alignment = Alignment(wrap_text=True)
for row in range(3, 102):
    grid.cell(row, 1, f"Item_{row}")
    grid.cell(row, 2, "München")
    grid.cell(row, 3, "ü").font = Font(name="Wingdings", size=11)
    grid.cell(row, 4, "ü").font = Font(name="Arial", size=11)
    for column in range(5, 31):
        grid.cell(row, column, f"{row}.{column}")
grid.cell(101, 30).value = "END_ZZ"
grid_book.save(root / "dense-grid.xlsx")

# Different orientations, hidden dimensions and non-contiguous visible sheets.
tabs = Workbook()
tabs.remove(tabs.active)
for title in ("First", "Private", "Second", "Secret", "Third"):
    sheet = tabs.create_sheet(title)
    if title in ("Private", "Secret"):
        sheet.sheet_state = "hidden" if title == "Private" else "veryHidden"
    sheet.page_setup.orientation = "landscape" if title == "Third" else "portrait"
    sheet["A1"] = title
    sheet["A2"] = "HIDDENROW"
    sheet["B1"] = "HIDDENCOL"
    sheet.row_dimensions[2].hidden = True
    sheet.column_dimensions["B"].hidden = True
    sheet["A3"] = "Visible"
    sheet.column_dimensions["A"].width = 20
tabs.save(root / "tabs.xlsx")
