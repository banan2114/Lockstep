# Build и deploy

## Автоматический workflow

Workflow `deploy` запускается на push в `main`. Он выполняет `./check.sh`, собирает `lockstep.rbxlx` через Rojo 7.8.1 и загружает его как артефакт запуска.

Публикация в Roblox выполняется, если заданы `place_id` и `universe_id`, включён `auto_deploy` и в GitHub Actions Secrets задан `ROBLOX_API_KEY` с scope `universe:publish`. Если условия публикации не выполнены, workflow пропускает upload; собранный артефакт остаётся доступен.

Публикацию можно вручную запустить через **Actions → deploy → Run workflow**.

## Локальная сборка

- `./dev.sh` — локальный Rojo serve.
- `./dev.sh build` — собрать `build.rbxlx`.
