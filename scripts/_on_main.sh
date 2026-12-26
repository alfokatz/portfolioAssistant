#!/usr/bin/env bash
# Sale con 0 si el repo está parado en la branch main. Lo usan los scripts de
# build: desde main solo se compila contra producción.
[ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" = "main" ]
