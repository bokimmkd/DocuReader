"""Mobile Chromium regression checks for the packaged offline Office reader.
Run scripts/prepare-office-assets.sh, install python-docx, openpyxl, playwright
and Chromium, then run this script at the repository root. CHROMIUM can
point to a local binary. All test documents are synthetic and stay in memory.
"""
import io
import os
import sys
from pathlib import Path

import docx
import openpyxl
from docx.shared import Pt
from playwright.sync_api import sync_playwright

ASSETS = Path(sys.argv[1] if len(sys.argv) > 1 else 'app/src/main/assets/office')


def word():
    doc = docx.Document()
    for n in range(3):
        if n:
            doc.add_page_break()
        for i in range(15):
            p = doc.add_paragraph(f'PAGE_{n} Ред {i} Читање на текст на кирилица и преглед на документ.')
            p.runs[0].font.size = Pt(12)
    out = io.BytesIO()
    doc.save(out)
    return out.getvalue()


def load(browser, data, kind, width, height):
    p = browser.new_page(viewport=dict(width=width, height=height), is_mobile=True,
                         has_touch=True, device_scale_factor=2)
    errors = []
    p.on('pageerror', lambda e: errors.append(str(e)))

    def respond(route):
        url = route.request.url
        if url == 'https://test.local/document/current':
            return route.fulfill(body=data)
        name = url.split('?')[0].split('/')[-1]
        asset = ASSETS / name
        if url.startswith('https://test.local/office/') and asset.is_file():
            return route.fulfill(path=asset)
        route.abort()

    p.route('**/*', respond)
    p.goto('https://test.local/office/reader.html?type=' + kind)
    p.locator('#status').wait_for(state='hidden', timeout=6000)
    assert p.evaluate('window.officeReady'), errors
    return p, errors


def check_word(browser, width, height):
    p, errors = load(browser, word(), 'word', width, height)
    pages = p.locator('section.docx')
    assert pages.count() == 3
    page = pages.nth(0)
    initial = page.bounding_box()
    assert abs(initial['width'] - (width - 16)) < 1, initial
    c = p.context.new_cdp_session(p)

    def touch(kind, *points):
        c.send('Input.dispatchTouchEvent', dict(type='touch' + kind, touchPoints=[
            dict(id=i, x=x, y=y) for i, (x, y) in enumerate(points)]))
        p.wait_for_timeout(42)

    def swipe(start, end):
        touch('Start', (start, 220))
        for i in range(1, 6):
            touch('Move', (start + (end - start) * i / 5, 220))
        touch('End')

    # Moving pinch midpoint, moving apart, then release. The same point
    # on the page should end up under the new midpoint in both dimensions.
    x, y = width // 2, min(height // 2, 250)
    touch('Start', (x, y - 50), (x, y + 50))
    for i in range(1, 11):
        touch('Move', (x + 3*i, y - 50 - 13*i), (x + 3*i, y + 50 + 9*i))
    touch('End')
    rect = page.bounding_box()
    scale = rect['width'] / initial['width']
    assert abs(scale - 3.2) < .01, scale
    delta_x = rect['x'] + scale * (x - initial['x']) - (x + 30)
    delta_y = rect['y'] + scale * (y - initial['y']) - (y - 20)
    assert max(abs(delta_x), abs(delta_y)) < 2, (delta_x, delta_y)
    assert abs(p.evaluate('visualViewport.scale') - 1) < .01
    for _ in range(2):
        swipe(28, width - 28)
    assert abs(page.bounding_box()['x']) < 1, page.bounding_box()
    for _ in range(4):
        swipe(width - 28, 28)
    edge = page.bounding_box()
    assert abs(edge['x'] + edge['width'] - width) < 1, edge
    assert abs(pages.nth(1).bounding_box()['x'] - initial['x']) < 1
    assert abs(pages.nth(2).bounding_box()['width'] - initial['width']) < 1
    p.evaluate('window.fitOfficePage()')
    assert abs(page.bounding_box()['x'] - initial['x']) < 1

    # A gesture ending with a finger still touching must continue to pan.
    p.evaluate('window.setOfficeZoom(1.39)')
    before = page.bounding_box()
    assert abs(before['width'] / page.evaluate('n => n.offsetWidth') - 1.39) < .01
    p.evaluate("""() => {
        const page = document.querySelector('section.docx');
        const send = (type, points) => page.dispatchEvent(new TouchEvent(type, {
            bubbles:true, cancelable:true,
            touches:points.map(([clientX,clientY],identifier) =>
                new Touch({identifier,target:page,clientX,clientY}))
        }));
        send('touchstart', [[150,160],[200,310]]);
        send('touchend', [[150,160]]);
        send('touchmove', [[190,140]]);
        send('touchend', []);
    }""")
    after = page.bounding_box()
    assert abs(after['x'] - before['x'] - 40) < 1, (before, after)
    assert abs(after['y'] - before['y'] + 20) < 1, (before, after)
    assert p.evaluate('window.prepareOfficePrint(false)') is None
    p.evaluate('window.captureWReaderPdfSnapshot()')
    assert p.evaluate("""() => {
      const doc=new DOMParser().parseFromString(window.wReaderSnapshotHtml,'text/html');
      const pages=doc.querySelectorAll('.docx-wrapper > section.docx');
      return window.wReaderSnapshotReady && !doc.querySelector('.word-pan') &&
        pages.length===3 && Array.from(pages).every((n,i)=>n.style.zoom==='1' && n.textContent.includes('PAGE_'+i));
    }""")
    # Middle-page controls leave the outer pages at their own scales.
    pages.nth(1).evaluate("n => n.scrollIntoView({block:'start'})")
    p.evaluate('changeOfficeZoom(0.2)')
    assert abs(page.bounding_box()['width'] - before['width']) < 1
    assert pages.nth(1).bounding_box()['width'] > initial['width'] + 100
    assert abs(pages.nth(2).bounding_box()['width'] - initial['width']) < 1
    p.emulate_media(media='print')
    assert pages.evaluate_all("nodes=>nodes.every(n=>getComputedStyle(n).zoom==='1')")
    assert not errors, errors
    p.close()
    print('PASS DOCX', width, height, 'pinch drift px', round(delta_x,2), round(delta_y,2))


def check_excel(browser):
    book = openpyxl.Workbook()
    book.active.append(['A', 'B', 'C', 'D', 'E', 'F', 'G'])
    out = io.BytesIO()
    book.save(out)
    p, errors = load(browser, out.getvalue(), 'excel', 360, 610)
    assert not p.locator('.word-pan').count()
    initial = p.evaluate('getOfficeZoom()')
    p.evaluate('changeOfficeZoom(0.1)')
    assert abs(p.evaluate('getOfficeZoom()') - initial - .1) < .001
    p.evaluate('fitOfficePage()')
    assert abs(p.evaluate('getOfficeZoom()') - initial) < .001
    assert not errors, errors
    p.close()
    print('PASS Excel zoom and fit')


with sync_playwright() as tools:
    browser = tools.chromium.launch(executable_path=os.environ.get('CHROMIUM'))
    for size in [(360, 610), (412, 760), (680, 360)]:
        check_word(browser, *size)
    check_excel(browser)
    browser.close()
