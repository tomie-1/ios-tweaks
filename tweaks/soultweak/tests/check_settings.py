"""Static regression checks for settings and logging. Run with Python 3."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(name):
    return (ROOT / name).read_text(encoding="utf-8")


menu = read("UI/Menu.m")
rows = re.findall(r'Option\(@"([^"]+)", (\w+), (YES|NO), @"[^"]+", @"[^"]+"\)', menu)
assert len(re.findall(r'Group\(@"', menu)) == 6
assert 'setImage:Orbit(' in menu
assert read("SoulTweak.m").count('@"handleRecallMessageWith:"') == 1
assert "current != l" in read("SoulTweak.m")
keys = dict(re.findall(r'const (\w+)\s*=\s*@"soulfx_([^"]+)"', read("Core/Config.m")))
assert len(rows) == len({keys[key] for _, key, _ in rows}) == 21
assert [key for _, key, default in rows if default == "YES"] == ["kFxOwnRecall"]
assert [row for row in rows if "日志" in row[0] or "log" in keys[row[1]]] == [
    ("调试日志", "kFxDebugLog", "NO")
]
for title, key, default in rows:
    value = "开" if default == "YES" else "关"
    assert f"|{title}|{keys[key]}|{value}|" in read("FEATURES.md"), title

assert "if (SoulDef(kFxDebugLog)) SoulWriteLog" in read("Core/Logger.h")
assert not re.search(r'@"[^"]+"\s*:\s*kFxDebugLog', read("Core/Config.m"))
for file in ROOT.rglob("*.m"):
    source = file.read_text(encoding="utf-8")
    assert file.relative_to(ROOT).as_posix() in read("tweak.env"), file
    if file != ROOT / "Core/Logger.m":
        assert not re.search(r'\b(NSLog|os_log|SoulWriteLog)\s*\(|@"soulfx\.log"', source), file
    for call in re.findall(r"SoulLog\((.*?)\);", source, re.S):
        assert not re.search(r"absoluteString|HTTPBody|msgId|\bmid\b|url=|body=|RESP ", call), call
print("OK: 21 settings, documented defaults, single opt-in logger")
