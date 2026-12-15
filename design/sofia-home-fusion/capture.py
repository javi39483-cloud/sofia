"""Capturas headless de prototype-home.html (staging). Playwright/Chromium, patrón de sofia-shell-tvos/capture.py."""
from playwright.sync_api import sync_playwright
from pathlib import Path
HERE = Path(__file__).parent
URL = (HERE / "prototype-home.html").as_uri()

def shot(page, name):
    page.wait_for_timeout(500)
    page.screenshot(path=str(HERE / name))
    print(name, (HERE / name).stat().st_size)

with sync_playwright() as p:
    b = p.chromium.launch()
    pg = b.new_page(viewport={"width": 1280, "height": 800})
    pg.goto(URL + "?tier=high&welcome=0"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaHome.setFocus(0, 8)")
    shot(pg, "prototype-home.png")
    pg.goto(URL + "?tier=high&page=2&welcome=0"); pg.wait_for_timeout(300)
    shot(pg, "prototype-home-page2.png")
    pg.goto(URL + "?tier=high&cc=1&welcome=0"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaHome.setFocus(0, 8)")
    shot(pg, "prototype-controlcenter.png")
    pg.goto(URL + "?tier=basic&welcome=0"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaHome.setFocus(0, 8)")
    shot(pg, "prototype-basic.png")
    pg.goto(URL + "?tier=high&lib=1&welcome=0"); pg.wait_for_timeout(300)
    shot(pg, "prototype-biblioteca.png")
    # 6 galería de temas: vista Temas con Océano en vista previa (sin aplicar)
    pg.goto(URL + "?tier=high&view=temas&welcome=0"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaHome.previewTheme('oceano-profundo')")
    shot(pg, "prototype-theme-gallery.png")
    # 7 tema alternativo aplicado en Inicio: Océano (iconos redondos, dock sólido)
    pg.goto(URL + "?tier=high&theme=oceano-profundo&welcome=0"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaHome.setFocus(0, 8)")
    shot(pg, "prototype-theme-oceano.png")
    # 8 bienvenida paso 1: decisión al ingresar (estado inicial, sin preferencias)
    pg.goto(URL + "?tier=high"); pg.wait_for_timeout(300)
    shot(pg, "prototype-welcome.png")
    # 9 bienvenida paso 2: elegir tema con Océano en vista previa
    pg.goto(URL + "?tier=high&welcome=theme"); pg.wait_for_timeout(300)
    pg.evaluate("SofiaHome.selectWelcomeMode('fusion')")
    pg.evaluate("SofiaHome.previewTheme('oceano-profundo')")
    shot(pg, "prototype-welcome-theme.png")
    pg.close(); b.close()
print("done")
