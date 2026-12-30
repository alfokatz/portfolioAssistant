# Gold gratis para la beta de TestFlight

Con el interruptor prendido, las primeras 200 cuentas nuevas que confirman su mail (o entran con Google/Apple) quedan en Gold 30 días y después vuelven solas a Free. Migración: `20261230200000_beta_gold.sql`.

Se corre en el SQL editor de Supabase (producción).

| Cuándo | Qué |
|---|---|
| Al abrir la beta, antes de publicar el link | `select public.beta_gold_set(true);` |
| **Antes de publicar la app en la tienda** | `select public.beta_gold_set(false);` |
| Ver cuántos entraron | `select count(*) from public.beta_gold_grants;` |
| Cambiar el tope | `update public.app_config set value = value \|\| '{"max_users": 300}' where key = 'beta_gold';` |

- El servidor no sabe si la cuenta viene de TestFlight: vale para toda cuenta nueva mientras esté prendido. Por eso se apaga antes de publicar.
- Apagarlo no le saca el Gold a quien ya lo tiene.
- Las cuentas creadas antes de prenderlo no cambian.
- Si alguien borra su cuenta y se registra de nuevo, recibe otro mes.
- En Ajustes, quien tiene Gold por la beta ve igual "Gestionar suscripción": abre las suscripciones de Apple, donde no hay ninguna, porque no se cobra nada.
