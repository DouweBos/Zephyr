// The Garage's shop on the server: purchases kept per rider, drops and frame stages worked out from the stored rides,
// and POST /api/garage/buy (spec/engine/equipment.md).
import { GarageBuy, type GarageBuyAnswer } from "@zephyr/api";
import { computeProgression, garageShop, type Purchase, purchaseRefusal } from "@zephyr/engine";
import type { Ctx } from "./context";
import type { Env } from "./env";
import { HttpError, json, readJson } from "./http";
import { loadRider } from "./planning/state";

export async function loadPurchases(env: Env, userId: string): Promise<Purchase[]> {
  const { results } = await env.DB.prepare("SELECT item_id, price, bought_at FROM garage_purchases WHERE user_id = ? ORDER BY bought_at")
    .bind(userId)
    .all<{ item_id: string; price: number; bought_at: number }>();
  return results.map((r) => ({ item: r.item_id, price: r.price, at: r.bought_at }));
}

/** `POST /api/garage/buy` `{ item }`: needs the item's level and the drops; an item is bought once. */
export async function postGarageBuy(ctx: Ctx): Promise<Response> {
  const body = GarageBuy.safeParse(await readJson(ctx.request, 1024));
  if (!body.success) throw new HttpError("bad_request");
  const [rider, purchases] = await Promise.all([loadRider(ctx.env, ctx.userId, ctx.now), loadPurchases(ctx.env, ctx.userId)]);
  const level = computeProgression(rider.ctx, rider.activities, rider.state.plan, rider.ctx.now).level.number;
  const shop = garageShop(rider.activities, purchases, ctx.now);
  const refusal = purchaseRefusal(shop, body.data.item, level);
  if (refusal) return json({ error: "conflict", reason: refusal }, 409);
  const price = shop.items.find((i) => i.id === body.data.item)!.price;
  // Only while nothing else was spent since the balance above was read, so two buys at once can't spend it twice.
  const { meta } = await ctx.env.DB.prepare(
    `INSERT INTO garage_purchases (user_id, item_id, price, bought_at)
     SELECT ?, ?, ?, ? WHERE (SELECT COALESCE(SUM(price), 0) FROM garage_purchases WHERE user_id = ?) = ?
     ON CONFLICT DO NOTHING`,
  )
    .bind(ctx.userId, body.data.item, price, ctx.now, ctx.userId, shop.drops.spent)
    .run();
  if (!meta.changes) return json({ error: "conflict", reason: "Your drops changed meanwhile: try again." }, 409);
  const after = garageShop(rider.activities, [...purchases, { item: body.data.item, price, at: ctx.now }], ctx.now);
  return json({ shop: after } satisfies GarageBuyAnswer);
}
