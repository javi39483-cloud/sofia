"""Headless capture for prototype-shell.html (staging only). Playwright/Chromium."""
from playwright.sync_api import sync_playwright
from pathlib import Path
HERE = Path(__file__).parent
URL = (HERE / "prototype-shell.html").as_uri()

def shot(page, name):
    page.wait_for_timeout(450)
    page.screenshot(path=str(HERE / name))
    print(name, (HERE / name).stat().st_size)

with sync_playwright() as p:
    b = p.chromium.launch()
    # 1 desktop: focus mid-grid (Notas is grid idx 4; move to row2 col3 = idx 9 Ayuda)
    pg = b.new_page(viewport={"width": 1280, "height": 800})
    pg.goto(URL + "?tier=high"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaProto.setFocus('grid', 9)")
    shot(pg, "prototype-desktop.png")
    # 2 shelf: focus on a shelf card
    pg.goto(URL + "?tier=high"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaProto.setFocus('shelf', 1)")
    shot(pg, "prototype-shelf.png")
    # 3 basic tier flattened
    pg.goto(URL + "?tier=basic"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaProto.setFocus('grid', 9)")
    shot(pg, "prototype-basic.png")
    # 4 Escritorio mock (build2 sync): full-surface demo page
    pg.goto(URL + "?tier=high"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaProto.setPage('desk')")
    shot(pg, "prototype-escritorio.png")
    # 5 Ejecución mock: live-tasks demo list
    pg.goto(URL + "?tier=high"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaProto.setPage('ejec')")
    shot(pg, "prototype-ejecucion.png")
    pg.close(); b.close()
print("done")
