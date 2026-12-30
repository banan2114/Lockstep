#!/usr/bin/env bash
# Одна команда для всего локального: ./dev.sh [serve|build|upload]
# Стил-тулзы качаются в .tools/ сами, в git попадает только код.
set -u
cd "$(dirname "$0")"

ROJO_VER="7.8.1"
TOOLS=".tools"

find_rojo() {
    command -v rojo >/dev/null 2>&1 && { echo "rojo"; return 0; }
    [ -x "$TOOLS/rojo" ] && { echo "$TOOLS/rojo"; return 0; }
    if [ "$(uname -s)" != "Linux" ]; then
        echo "rojo не найден. На macOS/Windows поставь один раз:" >&2
        echo "  https://github.com/rojo-rbx/rojo/releases/tag/v$ROJO_VER" >&2
        echo "(Linux-бинарник здесь не запустится — это не ошибка скрипта.)" >&2
        return 1
    fi
    echo "качаю rojo $ROJO_VER..." >&2
    mkdir -p "$TOOLS"
    curl -sL -o "$TOOLS/rojo.zip" \
        "https://github.com/rojo-rbx/rojo/releases/download/v$ROJO_VER/rojo-$ROJO_VER-linux-x86_64.zip" || return 1
    unzip -oq "$TOOLS/rojo.zip" -d "$TOOLS" || return 1
    chmod +x "$TOOLS/rojo" || return 1
    echo "$TOOLS/rojo"
}

ROJO=$(find_rojo) || exit 1
action="${1:-serve}"

case "$action" in
serve)
    echo "1) В Studio: плагин Rojo -> Connect (если плагина нет: $ROJO plugin install)"
    echo "2) Второй терминал не нужен: правишь файлы, Studio обновляется сам"
    echo "3) Ctrl+C — остановить"
    exec "$ROJO" serve
    ;;
build)
    exec "$ROJO" build -o build.rbxlx
    ;;
upload)
    PLACE=$(python3 -c "import json;print(json.load(open('deploy.config.json'))['place_id'] or '')")
    UNI=$(python3 -c "import json;print(json.load(open('deploy.config.json'))['universe_id'] or '')")
    [ -z "$PLACE" ] && { echo "впиши place_id и universe_id в deploy.config.json"; exit 1; }
    [ -z "${ROBLOX_API_KEY:-}" ] && { echo "нужен ключ: export ROBLOX_API_KEY=... (scope universe:publish)"; exit 1; }
    exec "$ROJO" upload --asset-id "$PLACE" --universe-id "$UNI" --api-key "$ROBLOX_API_KEY"
    ;;
*)
    echo "использование: ./dev.sh [serve|build|upload]"; exit 1
    ;;
esac
