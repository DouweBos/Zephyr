// The Garage's shop: the drop balance, frames, wheels and kit as GET /api/achievements' Garage part carries them, and
// POST /api/garage/buy (spec/engine/equipment.md).
import { z } from "zod";

export const GarageStage = z.object({
  number: z.number().int(),
  of: z.number().int(),
  km: z.number(),
  nextKm: z.number().optional(),
  next: z.string().optional(),
});

export const GarageShopItem = z.object({
  id: z.string(),
  slot: z.enum(["frame", "wheels", "kit"]),
  name: z.string(),
  kind: z.string(),
  model: z.string(),
  tyres: z.enum(["road", "gravel"]).optional(),
  cdaDelta: z.number().optional(),
  kg: z.number().optional(),
  aeroStars: z.number().optional(),
  weightStars: z.number().optional(),
  price: z.number().int(),
  level: z.number().int(),
  owned: z.boolean(),
  stage: GarageStage.optional(),
});
export type GarageShopItem = z.infer<typeof GarageShopItem>;

export const GarageShop = z.object({
  drops: z.object({ balance: z.number().int(), earned: z.number().int(), spent: z.number().int() }),
  items: z.array(GarageShopItem),
});
export type GarageShop = z.infer<typeof GarageShop>;

/** `POST /api/garage/buy`: one item of the shop, by id; answers the shop after it, or a refusal with its reason (409). */
export const GarageBuy = z.object({ item: z.string().min(1).max(64) });
export type GarageBuy = z.infer<typeof GarageBuy>;
export const GarageBuyAnswer = z.object({ shop: GarageShop });
export type GarageBuyAnswer = z.infer<typeof GarageBuyAnswer>;
