#!/usr/bin/env bash
# Imprime los DART_DEFINES que recibe ($1, formato de Flutter: base64 separado
# por comas) con la config de env/prod.json en lugar de la que traían. Conserva
# los defines propios de Flutter.
set -euo pipefail
python3 -I - "${1:-}" <<'PY'
import base64, json, os, sys

prod = json.load(open("env/prod.json"))
ours = set(prod)
if os.path.exists("env/develop.json"):
    try:
        ours |= set(json.load(open("env/develop.json")))
    except ValueError:
        pass  # develop roto no tiene que frenar un build de producción

keep = []
for part in filter(None, sys.argv[1].split(",")):
    if base64.b64decode(part).decode().split("=", 1)[0] not in ours:
        keep.append(part)

def text(v):
    return v if isinstance(v, str) else json.dumps(v)

print(",".join(keep + [base64.b64encode(f"{k}={text(v)}".encode()).decode() for k, v in prod.items()]))
PY
