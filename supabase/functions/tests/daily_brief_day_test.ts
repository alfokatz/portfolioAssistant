// El día que manda la app (fecha local) contra el reloj UTC del servidor.
// Puro, sin base.

import { assertEquals } from "jsr:@std/assert@1";
import { validDay } from "../daily-brief/handler.ts";

const at = (iso: string) => Date.parse(iso);

Deno.test("validDay: ayer, hoy o mañana en UTC por fecha de calendario", () => {
  // 21:16 en Argentina (UTC-3) del 15 = 00:16 UTC del 16: el 15 es "ayer" y
  // vale. Antes quedaba afuera por pasar 24 h desde las 00:00 UTC del 15.
  assertEquals(validDay("2026-12-15", at("2026-12-16T00:16:00Z")), true);
  assertEquals(validDay("2026-12-15", at("2026-12-16T23:59:00Z")), true);
  assertEquals(validDay("2026-12-16", at("2026-12-16T00:16:00Z")), true);
  // Asia (UTC+9) ya en el 17 a las 15:00 UTC del 16.
  assertEquals(validDay("2026-12-17", at("2026-12-16T15:00:00Z")), true);
  // Fuera de la ventana.
  assertEquals(validDay("2026-12-14", at("2026-12-16T00:16:00Z")), false);
  assertEquals(validDay("2026-12-18", at("2026-12-16T23:59:00Z")), false);
  // Mal formados.
  assertEquals(validDay("2026-02-30", at("2026-02-28T12:00:00Z")), false);
  assertEquals(validDay("15-12-2026", at("2026-12-16T00:16:00Z")), false);
  assertEquals(validDay(null, at("2026-12-16T00:16:00Z")), false);
});
