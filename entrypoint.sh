#!/bin/sh
set -e

# Root-проход: bind mount принадлежит root с хоста -> сбрасываем привилегии.
if [ "$(id -u)" = "0" ]; then
  mkdir -p /messenger/uploads
  chown nobody:root /messenger/uploads
  exec su-exec nobody "$0" "$@"
fi

# Всё под nobody (uid 65534).
# su-exec перезаписывает HOME из passwd (у nobody это "/") — фиксируем явно.
export HOME=/messenger

# Ждем базу
while ! nc -z postgres 5432; do sleep 0.5; done

echo "=== Creating Database if not exists ==="
/messenger/bin/messenger eval "Messenger.Release.create()"

echo "=== Running Ecto Migrations ==="
/messenger/bin/messenger eval "Messenger.Release.migrate()"

echo "=== Starting Phoenix Server ==="
if [ $# -gt 0 ]; then
  echo "=== Executing Custom Command ==="
  exec "$@"
else
  echo "=== Starting Phoenix Server ==="
  PHOENIX_SERVER=true exec /messenger/bin/messenger start
fi