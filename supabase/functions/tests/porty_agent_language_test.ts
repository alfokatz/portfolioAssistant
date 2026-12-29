import { assertEquals } from "jsr:@std/assert@1";
import { withAppLanguage } from "../porty-agent/store.ts";

const db = (result: { data: unknown; error: unknown } | Error) => ({
  from: () => ({
    select: () => ({
      in: () => result instanceof Error ? Promise.reject(result) : Promise.resolve(result),
    }),
  }),
  // deno-lint-ignore no-explicit-any
}) as any;

const items = [
  { user_id: "a", locale: "es" as const },
  { user_id: "b", locale: "en" as const },
  { user_id: "c", locale: "es" as const },
];

Deno.test("el idioma de la app le gana al del registro de notificaciones", async () => {
  const out = await withAppLanguage(
    db({ data: [{ user_id: "a", language: "en" }, { user_id: "b", language: null }], error: null }),
    items,
  );
  assertEquals(out.map((i) => i.locale), ["en", "en", "es"]);
});

Deno.test("si no se puede leer, queda el que había", async () => {
  assertEquals(await withAppLanguage(db({ data: null, error: { message: "x" } }), items), items);
  assertEquals(await withAppLanguage(db(new Error("red")), items), items);
});
