#!/usr/bin/env bash
# IPA para TestFlight contra la branch develop de Supabase (pastilla DEV).
# Parado en main, sale contra producción y sin la pastilla.
# Ver docs/runbooks/build-entornos.md. No usar Archive de Xcode.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# Desde main se compila siempre contra producción, también para TestFlight.
if scripts/_on_main.sh; then
  echo "▶ Estás en main: el build sale contra PROD, sin la pastilla DEV"
  exec scripts/build_prod.sh "$@"
fi
ENV_FILE="env/develop.json"

scripts/_check_env.sh "$ENV_FILE" develop
echo "▶ Buildeando IPA para TestFlight → entorno DEVELOP"
flutter build ipa --release --dart-define-from-file="$ENV_FILE" "$@"
echo "✓ IPA (develop) en build/ios/ipa/"
