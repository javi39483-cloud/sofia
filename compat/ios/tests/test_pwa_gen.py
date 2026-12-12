import importlib.util
import shlex
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("pwa_gen", HERE.parent / "pwa_gen.py")
pwa_gen = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pwa_gen)


def exec_line(entry_text):
    for line in entry_text.splitlines():
        if line.startswith("Exec="):
            return line[len("Exec="):]
    raise AssertionError("sin línea Exec=")


def test_slugify_basics():
    assert pwa_gen.slugify("Mi Banco!") == "mi-banco"
    assert pwa_gen.slugify("  Óscar Ñandú  ") == "oscar-nandu"
    assert pwa_gen.slugify("") == "app-web"
    assert pwa_gen.slugify("!!!") == "app-web"


def test_slugify_blocks_path_traversal():
    slug = pwa_gen.slugify("../../etc/passwd")
    assert slug == "etc-passwd"
    assert "/" not in slug and "\\" not in slug and ".." not in slug
    assert pwa_gen.slugify("..\\..\\evil") == "evil"
    assert pwa_gen.slugify("a/b/c") == "a-b-c"


def test_valid_url_exact_exec_quoting():
    entry = pwa_gen.make_entry("YouTube", "https://www.youtube.com")
    assert "Name=YouTube" in entry
    assert exec_line(entry) == "firefox-esr https://www.youtube.com"
    assert "Categories=Network;WebBrowser;" in entry
    assert "Terminal=false" in entry
    assert shlex.split(exec_line(entry)) == ["firefox-esr", "https://www.youtube.com"]


@pytest.mark.parametrize("url", [
    "file:///etc/passwd",
    "ftp://example.com/x",
    "example.com/sin-esquema",
    "https://exa mple.com/",
    "https://example.com/a b",
    'https://example.com/";rm -rf /',
    "https://example.com/'$(id)'",
    "https://example.com/%20codificada",
    "https://example.com/<script>",
    "",
])
def test_invalid_urls_rejected(url):
    with pytest.raises(ValueError):
        pwa_gen.make_entry("X", url)


def test_shell_metachars_neutralized_by_quoting():
    url = "https://example.com/$(id);cat"
    entry = pwa_gen.make_entry("X", url)
    quoted = exec_line(entry)
    assert quoted == "firefox-esr " + shlex.quote(url)
    # Round-trip exacto: el lanzador recibe la URL como UN solo argv.
    assert shlex.split(quoted) == ["firefox-esr", url]


def test_query_url_with_ampersand_quoted_roundtrip():
    url = "https://example.com/buscar?a=1&b=2"
    entry = pwa_gen.make_entry("Buscar", url)
    assert shlex.split(exec_line(entry)) == ["firefox-esr", url]


def test_create_entry_writes_desktop_and_no_traversal(tmp_path):
    out = pwa_gen.create_entry("../../etc/passwd", "https://example.com", tmp_path)
    assert out.parent == tmp_path
    assert out.name == "genesis-etc-passwd.desktop"
    text = out.read_text(encoding="utf-8")
    assert text.startswith("[Desktop Entry]\n")


def test_slug_collisions_get_suffix_not_overwrite(tmp_path):
    first = pwa_gen.create_entry("Mi Banco", "https://uno.example.com", tmp_path)
    second = pwa_gen.create_entry("Mi Banco", "https://dos.example.com", tmp_path)
    assert first.name == "genesis-mi-banco.desktop"
    assert second.name == "genesis-mi-banco-2.desktop"
    assert "uno.example.com" in first.read_text(encoding="utf-8")
    assert "dos.example.com" in second.read_text(encoding="utf-8")


def test_icon_generated_when_pil_available(tmp_path):
    pytest.importorskip("PIL")
    out = pwa_gen.create_entry("YouTube", "https://www.youtube.com", tmp_path)
    icon = tmp_path / "icons" / f"{out.stem}.png"
    assert icon.exists()
    assert icon.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
    assert f"Icon={icon}" in out.read_text(encoding="utf-8")


def test_main_success_and_bad_url(tmp_path):
    ok = pwa_gen.main(["YouTube", "https://www.youtube.com", "--out-dir", str(tmp_path)])
    assert ok == 0
    assert (tmp_path / "genesis-youtube.desktop").exists()
    bad = pwa_gen.main(["X", "file:///etc/passwd", "--out-dir", str(tmp_path)])
    assert bad == 2
    assert not (tmp_path / "genesis-x.desktop").exists()


def test_name_with_newline_rejected():
    with pytest.raises(ValueError):
        pwa_gen.make_entry("Malo\nExec=evil", "https://example.com")
