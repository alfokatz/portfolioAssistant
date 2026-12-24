# Develop: migración fuera de orden (2026-12-09)

Estado: diagnóstico y plan. Nada se aplicó ni se desplegó. Lo ejecuta el usuario.

## Síntoma

`deploy-supabase-develop.yml` falla en "Migraciones pendientes (vista previa)" (`supabase db push --remote --dry-run`):

```
Found local migration files to be inserted before the last migration on remote database.
Rerun the command with --include-all flag to apply these migrations:
supabase/migrations/20261120000000_etoro_reconnect_replaces_kept.sql
```

El paso de edge functions está después, así que **tampoco se despliega ninguna función** desde ninguna rama mientras esto siga roto. Primer run fallido en `develop`: 45112931627 (23/11, merge del PR #31). Último: 48212837734 (09/12, rama `feature/porty_persistent_agent`). Los logs de Actions ya no se pudieron bajar por API (vienen vacíos); el texto del error es el que pasó el usuario.

## 1. Qué es la migración y por qué quedó afuera

`supabase/migrations/20261120000000_etoro_reconnect_replaces_kept.sql` hace un solo `create or replace function public.etoro_apply_sync(uuid, jsonb, jsonb, jsonb, text, date)`. Antes de insertar lo que llega de eToro, borra las posiciones `source = 'manual'` del usuario cuyo id coincide con una que llega (abiertas, por `id` y `open_id`; cerradas, por `id`). Arregla que al reconectar eToro el insert chocaba con `positions_pkey` y el sync fallaba entero. Re-declara `revoke`/`grant` (solo `service_role`).

- Autor: alfonsokatzenstein2001, commit `d7a790f`, 2026-11-19 23:17 -0300 (`git log --follow`: un solo commit, sin renombres). Rama `fix/etoro-reconnect-manual`, PR #31.
- Por qué quedó sin aplicar: el PR #31 salió de `develop` antes del 20/11 y se mergeó el **23/11 01:37 -0300** (`5a38221`). Mientras tanto el PR #32 (`feature/porty_news_next_level`, daily brief) se mergeó el 20/11 16:26 UTC (`651dfef`) y su deploy aplicó en develop las migraciones `20261121100000` a `20261125100000`. Cuando llegó la del 20/11, la base de develop ya tenía versiones posteriores y la CLI la considera "insertada antes de la última". No hay error de nadie: el timestamp se generó el 19-20/11 y el merge fue 3 días después.

## 2. ¿Es seguro aplicarla fuera de orden?

Sí. Revisado:

- **Idempotente:** es `create or replace function` con la misma firma; correrla dos veces da lo mismo. No toca datos ni tablas.
- **No choca con migraciones posteriores:** `grep etoro_apply_sync supabase/migrations` solo da `20261009000000_etoro_sync`, `20261010000000_etoro_holdings` y esta. Ninguna de `daily_brief` (1121 a 1124), `disable_nytimes_source` (1125) ni las de `porty_agent` (`20261209100000` a `100300`) la redefine, así que el orden relativo no cambia el resultado final. El cuerpo nuevo reemplaza al de `20261010000000` (el último que la definía) y usa `unique (user_id, source, external_id)` de `positions`/`closed_positions`, que ya existe.
- **Compatibilidad con la edge function:** `supabase/functions/etoro-sync/store.ts:335` ya manda `open_id`. Con la función vieja ese campo se ignoraba; con la nueva se usa. Si quedó `etoro-sync` viejo desplegado, tampoco rompe (el campo es opcional).
- **Producción (`main`) no tiene el problema hoy.** `main` no contiene `d7a790f` ni las de `daily_brief`; su última migración es `20261117120000_goal_currency`. El último run de `deploy-supabase.yml` fue OK (20/11, PR #29). Cuando se mergee `develop` a `main`, las migraciones pendientes (1120 a 1209) entran todas juntas y en orden, así que **no hay problema**, siempre que no se aplique antes en producción algo con timestamp posterior a `20261120000000` sin que entre esta (ej. un hotfix directo a `main`). `deploy-supabase.yml` no tiene `--include-all`: si pasara, fallaría igual y de forma visible.
- Dato a confirmar (no tengo credenciales): en develop, `supabase migration list --linked` tiene que mostrar `20261120000000` solo en la columna Local. Si el dry-run lista únicamente esa, no hay otras fuera de orden.

## 3. Plan recomendado

Opción recomendada: **A, aplicar con `--include-all` una sola vez desde la máquina del usuario**. No cambia archivos, no toca `.github/`, y deja la misma versión (`20261120000000`) en develop, en git y, más adelante, en producción.

### Paso a paso (lo corre el usuario)

Datos de develop: `SUPABASE_DEV_PROJECT_REF` y `SUPABASE_DEV_DB_PASSWORD` (environment `development` de GitHub; el usuario los tiene en Supabase, no van al repo ni a logs).

```bash
cd portfolioAssistant
git checkout develop && git pull          # el archivo ya está en develop
supabase link --project-ref <REF_DEVELOP>
supabase migration list --linked          # 1120 debe estar solo en Local
supabase db push --linked --include-all --dry-run   # debe listar SOLO 20261120000000
supabase db push --linked --include-all             # aplica (pide confirmar)
supabase migration list --linked          # 1120 ahora en Local y Remote
```

Verificar que la función quedó nueva (SQL editor de la rama develop):

```sql
select pg_get_functiondef('public.etoro_apply_sync(uuid,jsonb,jsonb,jsonb,text,date)'::regprocedure)
  like '%replacedManualClosed%' as aplicada;   -- true
```

Después: GitHub, Actions, **Deploy Supabase (develop)**, Run workflow en `develop`. El dry-run tiene que pasar y mostrar vacío; el workflow aplica lo pendiente (nada) y despliega todas las edge functions. Luego, en `feature/porty_persistent_agent` (PR #33): re-correr el último run o pushear; las 4 migraciones `20261209100000` a `100300` son posteriores a la última remota (`20261125100000`), así que entran en orden al mergear el PR a `develop`. Desde la rama de feature solo se muestran en la vista previa.

Prueba de humo (con `porty-qa-engineer` si hace falta): reconectar eToro en el flavor development con una cuenta que haya desconectado conservando posiciones; el sync tiene que terminar sin "no se pudo actualizar desde eToro" y sin duplicados.

### Riesgos y rollback

- `--include-all` aplica **todas** las migraciones locales no registradas en remoto. Por eso el `--dry-run` previo: si lista algo más que la 1120, frenar y revisar.
- Es develop, no producción; la función se puede volver a la versión previa re-ejecutando el `create or replace` de `20261010000000_etoro_holdings.sql` (solo la función) a mano. No hay datos migrados que deshacer.
- Si el `db push` falla a la mitad, no queda registrada y se puede repetir (idempotente).

### Alternativas descartadas

- **B. Renombrar con timestamp nuevo** (ej. `20261209090000_...`): evita `--include-all`, pero implica borrar/renombrar una migración ya commiteada (el hook de `.claude/settings.json` lo bloquea, hay que pedir OK explícito) y hace que develop y git diverjan en versión respecto de los que ya tengan la vieja. Solo sirve si no se quiere tocar develop a mano.
- **C. `workflow_dispatch` con `--include-all`:** el workflow hoy no tiene input para eso y `.github/` va en PR aparte. Dejar `--include-all` fijo es peligroso (aplicaría cualquier cosa fuera de orden sin mirar). Si se quiere, un input booleano `include_all` que solo aplique si `github.ref == develop`, en el PR aparte de abajo.
- **D. Aplicarla a mano con SQL y `supabase migration repair --status applied 20261120000000`:** sirve de plan B si `db push` falla, pero es más manual y deja más lugar a error.

## 4. Regla de CI propuesta (PR aparte, solo `.github/` y script)

Objetivo: que un PR no pueda traer una migración con timestamp menor que la última de la rama base. Esa es la condición exacta que rompió develop (el PR #31 traía `20261120...` y la base ya tenía `20261125...`).

Agregar a `ci.yml` un job `migraciones-orden`, solo en PRs con cambios en `supabase/migrations/`, y sumarlo a `needs` de `CI ok`. Script sugerido (`scripts/check-migration-order.sh`):

```bash
#!/usr/bin/env bash
# Falla si el PR agrega una migración con versión menor que la última de la base.
set -euo pipefail
base="${1:-origin/develop}"
last=$(git ls-tree --name-only "$base" supabase/migrations/ \
  | sed -E 's#.*/([0-9]+)_.*#\1#' | sort | tail -1)
bad=0
for f in $(git diff --name-only --diff-filter=A "$base"...HEAD -- supabase/migrations/); do
  v=$(basename "$f" | sed -E 's/^([0-9]+)_.*/\1/')
  if [ "$v" -lt "$last" ]; then
    echo "::error file=$f::versión $v anterior a la última de $base ($last). Renombrala con un timestamp nuevo antes de mergear."
    bad=1
  fi
done
exit $bad
```

Notas: el job necesita `fetch-depth: 0`. Compara contra la **rama base real del PR** (`origin/${{ github.base_ref }}`). Limitación: solo detecta contra lo que ya está mergeado; dos PRs abiertos en paralelo con la rebase tardía se atrapan recién cuando el segundo se actualiza contra la base (por eso conviene exigir "branch up to date" en la protección de `develop`). Complemento opcional: que el PR a `main` compare contra `main`.

Además, regla de proceso para `docs/runbooks/ci-cd.md` y `REVIEW.md` (también en PR aparte): si una rama vive más de un día y otra rama mergea migraciones antes, renombrar las propias con un timestamp nuevo **antes** de mergear (en la rama, no hay nada aplicado todavía).

## Qué tiene que aprobar o correr el usuario

1. Correr los comandos del punto 3 contra develop (necesita las credenciales; yo no las tengo ni las usé).
2. Re-correr el workflow de develop y confirmar que despliega las funciones.
3. Aprobar, en PR aparte, el job de CI del punto 4 (toca `.github/`).
