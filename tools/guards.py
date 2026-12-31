#!/usr/bin/env python3
"""Машинные стражи инвариантов Lockstep.

Смысл: и исполнитель, и ревьюер — модели, и ошибаются они коррелированно.
Поэтому правила из AGENT_BRIEF.md проверяются не глазами, а здесь, в CI.
Каждый страж — это grep с внятным сообщением: что нашёл, где, почему это BLOCK.

Запуск: python3 tools/guards.py   (код возврата 1 = есть нарушения)
"""

import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
violations = []


def fail(guard, path, line, text, why):
    violations.append(f"[{guard}] {path}:{line}\n    {text.strip()}\n    -> {why}")


def read(rel):
    p = ROOT / rel
    if not p.exists():
        return None
    return p.read_text(encoding="utf-8").splitlines()


def scan(guard, rel, pattern, why, allow=None):
    lines = read(rel)
    if lines is None:
        return
    rx = re.compile(pattern)
    for i, line in enumerate(lines, 1):
        if rx.search(line):
            if allow and allow(line):
                continue
            fail(guard, rel, i, line, why)


# --- 1. Симуляция обязана быть детерминированной -----------------------------
NONDET = r"\b(os\.clock|tick\s*\(|math\.random|Random\.new|GetServerTimeNow|DateTime\.now|os\.time|task\.wait|wait\s*\()"
DETERMINISTIC_MODULES = (
    "src/shared/Sim.lua",
    "src/shared/Commands.lua",
    "src/shared/Pacer.lua",
    "src/shared/Tickbase.lua",
    "src/shared/CmdQueue.lua",
    "src/shared/CmdPump.lua",
    "src/shared/Pipeline.lua",
)
for f in DETERMINISTIC_MODULES:
    scan(
        "determinism",
        f,
        NONDET,
        "предсказание клиента и истина сервера разъедутся: внутри симуляции нет места времени и рандому",
    )

# --- 2. Сервер не читает состояние из клиентских аргументов ------------------
SERVER_STATE = r"(\[[^\]]*\])*\s*\.\s*(Position|CFrame|Velocity|AssemblyLinearVelocity|Health)\b"


def handler_bodies(path):
    """Возвращает [(номер строки, имя обработчика, имена аргументов, тело)]."""
    lines = read(path)
    if lines is None:
        return []
    out = []
    for i, line in enumerate(lines, 1):
        m = re.search(r"OnServerEvent:Connect\(\s*function\s*\(([^)]*)\)", line)
        if not m:
            continue
        args = [a.strip() for a in m.group(1).split(",") if a.strip()]
        body = "\n".join(lines[i - 1 : i + 40])
        out.append((i, args, body))
    return out


for path in sorted(str(p.relative_to(ROOT)) for p in (ROOT / "src" / "server").rglob("*.lua")):
    for line_no, args, body in handler_bodies(path):
        for arg in args:
            for j, bline in enumerate(body.splitlines()):
                if re.search(rf"\b{re.escape(arg)}\b" + SERVER_STATE, bline):
                    fail(
                        "trust",
                        path,
                        line_no + j,
                        bline,
                        f"сервер читает состояние из клиентского аргумента '{arg}': клиент присылает намерение, а не состояние",
                    )

# --- 3. «Видно ли тело» спрашивается только через шлюз ----------------------
for path in sorted(str(p.relative_to(ROOT)) for p in (ROOT / "src").rglob("*.lua")):
    if path == "src/shared/Bodies.lua":
        continue
    scan(
        "bodies-gateway",
        path,
        r'GetAttribute\(\s*"Parked"',
        "проверка видимости мимо Bodies: одна забытая проверка — и ESP снова работает",
    )

# --- 4. Никакого require по числовому id (чужая поставка) -------------------
for path in sorted(str(p.relative_to(ROOT)) for p in (ROOT / "src").rglob("*.lua")):
    scan(
        "no-foreign-require",
        path,
        r"require\s*\(\s*\d+\s*\)",
        "require по числовому asset id тянет чужой код в рантайм; зависимости — только из дерева репозитория",
    )

# --- 5. Секреты, бинарники и ассеты -----------------------------------------
# Сканируем рабочее дерево, а не только индекс: иначе свежесозданный файл
# проходит стражей до `git add` и проверка превращается в формальность.
try:
    listing = subprocess.run(
        ["git", "-C", str(ROOT), "ls-files", "-z", "-co", "--exclude-standard"],
        capture_output=True, text=True, check=True,
    ).stdout.split("\0")
    files = [f for f in listing if f]
except (subprocess.CalledProcessError, FileNotFoundError):
    files = [str(p.relative_to(ROOT)) for p in ROOT.rglob("*") if p.is_file()]

BAD_EXT = (".rbxl", ".rbxlx", ".rbxm", ".rbxmx", ".rbxlx.txt", ".secret", ".env")
for f in files:
    if f.endswith(BAD_EXT):
        fail("no-assets", f, 0, f, "бинарники и ассеты Roblox в репозитории не живут")

# Значение секрета — это литерал. Ссылка на переменную окружения, имя секрета
# в workflow или пустая строка секретом не являются, иначе страж воет на каждом CI-файле.
ASSIGN = re.compile(
    r"(?i)\b(api[_-]?key|secret|token|password|passwd|cookie|webhook)\b\s*[:=]\s*[\"']([^\"']{12,})[\"']"
)
URLS = re.compile(r"(?i)(discord(?:app)?\.com/api/webhooks/\S+|Bearer\s+[A-Za-z0-9._-]{20,})")
SKIP_DIRS = (".git/", ".tools/", "uploads/", "build/", "out/")


def looks_like_reference(value: str) -> bool:
    v = value.strip()
    return v.startswith("$") or v.startswith("{{") or "..." in v or "<" in v or v.lower() in ("changeme", "x")


for f in files:
    if f.startswith(SKIP_DIRS):
        continue
    p = ROOT / f
    if not p.is_file() or p.suffix not in (".lua", ".luau", ".py", ".sh", ".yml", ".yaml", ".json", ".toml", ".md", ""):
        continue
    for i, line in enumerate(p.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
        m = ASSIGN.search(line)
        if m and not looks_like_reference(m.group(2)):
            fail("no-secrets", f, i, line[:120], "литеральный секрет в файле; ключи живут в GitHub Secrets")
        if URLS.search(line) and "example" not in line.lower():
            fail("no-secrets", f, i, line[:120], "вебхук или bearer-токен в файле")

# --- Отчёт -----------------------------------------------------------------
if violations:
    print(f"СТРАЖИ: {len(violations)} нарушений\n")
    for v in violations:
        print(v)
    print("\nBLOCK: починить или объяснить в PR, почему страж не прав.")
    sys.exit(1)

print("СТРАЖИ: 0 нарушений (детерминизм, доверие, шлюз тел, зависимости, секреты)")
