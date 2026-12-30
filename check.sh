#!/usr/bin/env bash
# Локальный прогон того же, что делает CI. Не сдавать работу, если тут красное.
# Стил-тулзы не нужны в системе: недостающие скачиваются в .tools/ (в git не попадает).
set -u
cd "$(dirname "$0")"

# strict  (по умолчанию, CI): отсутствие тулчейна = КРАСНОЕ.
# offline (песочницы без сети/pip): недоступные тулзы пропускаются и перечисляются в отчёте.
MODE="${1:-strict}"
[ "$MODE" = "--offline" ] && MODE="offline"
SKIPPED=""

STYLUA_VER="2.7.0"
SELENE_VER="0.33.0"
TOOLS=".tools"
fail=0

ensure() { # ensure <имя> <url> <архив>
    local name="$1" url="$2" zip="$3"
    if command -v "$name" >/dev/null 2>&1; then
        echo "$name"
        return 0
    fi
    if [ "$MODE" = "offline" ]; then
        return 1
    fi
    mkdir -p "$TOOLS"
    if [ ! -x "$TOOLS/$name" ]; then
        echo "  скачиваю $name..." >&2
        curl -sL -o "$TOOLS/$zip" "$url" || return 1
        unzip -oq "$TOOLS/$zip" -d "$TOOLS" || return 1
        chmod +x "$TOOLS/$name" || return 1
    fi
    echo "$TOOLS/$name"
}

STYLUA=$(ensure stylua "https://github.com/JohnnyMorganz/StyLua/releases/download/v$STYLUA_VER/stylua-linux-x86_64.zip" stylua.zip) || STYLUA=""
SELENE=$(ensure selene "https://github.com/Kampfkarren/selene/releases/download/$SELENE_VER/selene-$SELENE_VER-linux.zip" selene.zip) || SELENE=""

run() { # run <подпись> <команда...>
    local label="$1"
    shift
    echo "== $label"
    if ! "$@"; then
        fail=1
        echo "  ^ КРАСНОЕ"
    fi
}

if [ -n "$STYLUA" ]; then
    run "stylua --check" "$STYLUA" --check .
else
    echo "== stylua: SKIPPED"; SKIPPED="$SKIPPED stylua"
    [ "$MODE" = "offline" ] || fail=1
fi

if [ -n "$SELENE" ]; then
    run "selene (src, roblox)" "$SELENE" --display-style quiet src
    echo "== selene (tests, lua51)"
    ( cd tests && "../$SELENE" --display-style quiet . ) || {
        fail=1
        echo "  ^ КРАСНОЕ"
    }
else
    echo "== selene: SKIPPED"; SKIPPED="$SKIPPED selene"
    [ "$MODE" = "offline" ] || fail=1
fi

HAVE_LUPA=1
if ! python3 -c "import lupa" >/dev/null 2>&1; then
    echo "== ставлю lupa (LuaJIT для тестов)"
    python3 -m pip install --quiet lupa >/dev/null 2>&1 || HAVE_LUPA=0
fi

run "стражи инвариантов" python3 tools/guards.py

if [ "$HAVE_LUPA" = "1" ]; then
    run "тесты" python3 tests/run.py
else
    echo "== тесты: SKIPPED (нет lupa)"; SKIPPED="$SKIPPED tests"
    [ "$MODE" = "offline" ] || fail=1
fi

if [ -n "$SKIPPED" ]; then
    echo
    echo "ПРОПУЩЕНО:$SKIPPED  (режим $MODE — проверит CI)"
fi

if [ "$fail" -ne 0 ]; then
    echo
    echo "ЕСТЬ КРАСНОЕ — работу не сдавать."
    exit 1
fi

echo
echo "Всё зелёное."
