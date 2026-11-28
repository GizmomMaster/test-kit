#!/usr/bin/env python3
"""Собирает презентацию в один самодостаточный HTML для просмотра в браузере.

Запуск:  python3 build-html.py            -> testrail-coverage.html рядом со скриптом
         python3 build-html.py out.html

Порядок слайдов и шрифты берутся из deck.json, стили — из deck.css.
Элементы платформы Slides (<x-shape>, <x-icon>) заменяются на inline-SVG.
Управление: ← → / PgUp PgDn / пробел / клик — листать; Home/End; N — заметки
докладчика; F — полный экран; #id слайда в адресе — переход к слайду.
Печать в PDF из браузера — по слайду на страницу.
"""
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent

# Иконки Lucide (viewBox 24, stroke = currentColor)
ICONS = {
    "Clock": '<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>',
    "Code": '<polyline points="16 18 22 12 16 6"/><polyline points="8 6 2 12 8 18"/>',
    "Link": '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/>'
            '<path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>',
    "Search": '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>',
    "Settings": '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08'
                'a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74'
                'l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73'
                'V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08'
                'a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74'
                'l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25'
                'a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
}

SHAPES = {
    "arrow-right": '<svg viewBox="0 0 40 22" preserveAspectRatio="none" aria-hidden="true">'
                   '<path d="M0 7h26V0l14 11-14 11v-7H0z"/></svg>',
}


def attrs(tag: str) -> dict:
    return dict(re.findall(r'([\w-]+)="([^"]*)"', tag))


def replace_icon(m: re.Match) -> str:
    a = attrs(m.group(1))
    name = a.get("name", "")
    if name not in ICONS:
        sys.exit(f"Неизвестная иконка x-icon name={name!r} — добавьте её в ICONS")
    style = f' style="{a["style"]}"' if "style" in a else ""
    cls = f' class="{a["class"]}"' if "class" in a else ""
    return (f'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" '
            f'stroke-linecap="round" stroke-linejoin="round"{cls}{style} aria-hidden="true">'
            f'{ICONS[name]}</svg>')


def replace_shape(m: re.Match) -> str:
    a = attrs(m.group(1))
    kind = a.get("kind", "")
    if kind not in SHAPES:
        sys.exit(f"Неизвестная фигура x-shape kind={kind!r} — добавьте её в SHAPES")
    cls = " ".join(filter(None, ["x-shape", a.get("class")]))
    style = f' style="{a["style"]}"' if "style" in a else ""
    return f'<span class="{cls}"{style}>{SHAPES[kind]}</span>'


def main() -> None:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "testrail-coverage.html"
    deck = json.loads((ROOT / "deck.json").read_text(encoding="utf-8"))
    css = (ROOT / "deck.css").read_text(encoding="utf-8")
    fonts = sorted({f["href"] for f in deck.get("faces", {}).values()})

    slides = []
    for sid in deck["order"]:
        src = (ROOT / "slides" / f"{sid}.html").read_text(encoding="utf-8")
        src = re.sub(r"<x-icon([^>]*)>\s*</x-icon>", replace_icon, src)
        src = re.sub(r"<x-icon([^>]*)/?>", replace_icon, src)
        src = re.sub(r"<x-shape([^>]*)>\s*</x-shape>", replace_shape, src)
        src = re.sub(r"<x-shape([^>]*)/?>", replace_shape, src)
        if "<x-" in src:
            sys.exit(f"slides/{sid}.html: остался необработанный элемент <x-…>")
        slides.append(src.strip())

    font_links = "\n".join(f'<link rel="stylesheet" href="{html.escape(h)}">' for h in fonts)
    page = TEMPLATE.format(
        title=html.escape(deck.get("title", "Презентация")),
        fonts=font_links,
        deck_css=css,
        slides="\n\n".join(slides),
    )
    out.write_text(page, encoding="utf-8")
    print(f"{out} — {len(slides)} слайдов")


TEMPLATE = """<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
{fonts}
<style>
/* ---- deck.css ---- */
{deck_css}
/* ---- просмотрщик ---- */
html, body {{ margin: 0; height: 100%; background: #0d1322; overflow: hidden; }}
#stage {{ position: absolute; left: 50%; top: 50%; width: 1920px; height: 1080px;
  transform-origin: 0 0; }}
#stage > section {{ position: absolute; inset: 0; width: 1920px; height: 1080px;
  box-sizing: border-box; overflow: hidden; margin: 0;
  visibility: hidden; opacity: 0; transition: opacity .25s ease; }}
#stage > section.current {{ visibility: visible; opacity: 1; }}
#stage > section aside {{ display: none; }}
/* анимации появления (.rise) — заново при каждом показе слайда */
#stage > section:not(.current) .rise {{ animation: none; }}
.x-shape {{ display: inline-flex; align-items: center; justify-content: center; flex: none; }}
.x-shape.arrow {{ background: none; color: #9A9380; }}
.x-shape svg {{ width: 100%; height: 100%; fill: currentColor; display: block; }}
#hud {{ position: fixed; right: 16px; bottom: 12px; font: 14px/1.2 Inter, Arial, sans-serif;
  color: #c9d3e3; opacity: .55; user-select: none; }}
#notes {{ position: fixed; left: 0; right: 0; bottom: 0; max-height: 40vh; overflow: auto;
  padding: 16px 24px 40px; background: rgba(13,19,34,.94); color: #f5f3ec;
  font: 18px/1.5 Inter, Arial, sans-serif; display: none; border-top: 2px solid #B4521C; }}
body.show-notes #notes {{ display: block; }}
@media print {{
  @page {{ size: 1920px 1080px; margin: 0; }}
  html, body {{ height: auto; overflow: visible; background: none; }}
  #stage {{ position: static; transform: none !important; width: auto; height: auto; }}
  #stage > section {{ position: relative; visibility: visible; opacity: 1;
    page-break-after: always; break-after: page; }}
  #hud, #notes {{ display: none !important; }}
  .rise {{ animation: none !important; opacity: 1 !important; transform: none !important; }}
}}
</style>
</head>
<body>
<div id="stage">
{slides}
</div>
<div id="notes"></div>
<div id="hud"></div>
<script>
(function () {{
  var stage = document.getElementById('stage');
  var slides = Array.prototype.slice.call(stage.querySelectorAll(':scope > section'));
  var hud = document.getElementById('hud'), notes = document.getElementById('notes');
  var i = 0;
  function fit() {{
    var s = Math.min(window.innerWidth / 1920, window.innerHeight / 1080);
    stage.style.transform = 'scale(' + s + ') translate(-50%, -50%)';
  }}
  function show(n, push) {{
    i = Math.max(0, Math.min(slides.length - 1, n));
    slides.forEach(function (el, k) {{ el.classList.toggle('current', k === i); }});
    var aside = slides[i].querySelector('aside');
    notes.textContent = aside ? aside.textContent.trim() : '(заметок нет)';
    hud.textContent = (i + 1) + ' / ' + slides.length + '   ·   N — заметки, F — полный экран';
    if (push !== false && slides[i].id) history.replaceState(null, '', '#' + slides[i].id);
  }}
  function fromHash() {{
    var id = decodeURIComponent(location.hash.slice(1));
    var k = slides.findIndex(function (el) {{ return el.id === id; }});
    show(k >= 0 ? k : 0, false);
  }}
  document.addEventListener('keydown', function (e) {{
    if (e.altKey || e.ctrlKey || e.metaKey) return;
    switch (e.key) {{
      case 'ArrowRight': case 'ArrowDown': case 'PageDown': case ' ': case 'Enter':
        show(i + 1); break;
      case 'ArrowLeft': case 'ArrowUp': case 'PageUp': case 'Backspace':
        show(i - 1); break;
      case 'Home': show(0); break;
      case 'End': show(slides.length - 1); break;
      case 'n': case 'N': case 'т': case 'Т': document.body.classList.toggle('show-notes'); break;
      case 'f': case 'F': case 'а': case 'А':
        if (document.fullscreenElement) document.exitFullscreen();
        else document.documentElement.requestFullscreen && document.documentElement.requestFullscreen();
        break;
      default: return;
    }}
    e.preventDefault();
  }});
  stage.addEventListener('click', function (e) {{
    if (e.target.closest('a')) return;
    show(e.clientX < window.innerWidth / 3 ? i - 1 : i + 1);
  }});
  window.addEventListener('resize', fit);
  window.addEventListener('hashchange', fromHash);
  fit(); fromHash();
}})();
</script>
</body>
</html>
"""

if __name__ == "__main__":
    main()
