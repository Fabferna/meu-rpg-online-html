import "server-only";
import { NextResponse } from "next/server";
import type { z } from "zod";
import type { User } from "@supabase/supabase-js";
import { getUser } from "@/lib/supabase/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { rateLimit } from "@/lib/security/rateLimit";
import { isSameOrigin, jsonError } from "@/lib/security/http";

type Ctx<T> = { user: User; body: T; admin: ReturnType<typeof createAdminClient> };

// Mensagens de erro de negócio lançadas pelas funções SQL → HTTP 4xx.
const BUSINESS_ERRORS = new Set([
  "not_enough_energy", "quest_already_running", "quest_not_finished", "no_quest", "in_battle",
  "not_enough_points", "invalid_points", "not_owner", "not_equippable", "no_character",
  "insufficient_funds", "energy_full", "already_owned", "daily_limit", "sold_out", "offer_expired",
  "already_claimed", "quest_already_done", "unknown_offer", "item_equipped",
  "already_in_guild", "guild_name_taken", "unknown_guild", "guild_full", "not_in_guild", "no_permission", "invalid_target", "boss_defeated", "muted", "max_upgrade", "region_locked", "guild_leader", "stale_battle", "invalid_action", "no_slot", "already_has_character", "friend_limit", "already_friends", "already_requested", "invalid_sale", "not_enough_items",
  "world_boss_closed", "guild_private", "no_request", "request_limit", "stale_talents", "no_encounter", "goal_incomplete", "no_item",
  "role_full", "vault_full", "vault_item_gone", "vault_locked", "bag_full",
  "map_not_entered", "in_duel", "map_recovering", "map_not_adjacent", "map_cooldown", "map_no_tile", "map_no_gateway",
  "map_already_safe", "map_recall_cooldown", "map_recall_channeling", "map_not_safe", "not_enough_fragments", "map_self",
  "map_not_same_tile", "map_safe_zone", "map_target_busy", "map_target_recovering", "map_target_shielded", "map_target_offline",
  "map_no_duel", "map_duel_over", "map_already_acted", "boss_dead", "bad_amount",
  "guild_level_low", "treasury_low", "expedition_limit", "already_on_expedition", "expedition_gone", "expedition_departed", "expedition_full", "expedition_running", "not_on_expedition",
]);

/**
 * Wrapper para TODA rota que altera estado do jogo:
 * Origin (CSRF) → sessão válida → rate limit → validação Zod → handler.
 */
export function action<S extends z.ZodType>(
  name: string,
  schema: S,
  handler: (ctx: Ctx<z.infer<S>>) => Promise<unknown>,
  limit = { max: 30, windowSec: 60 },
) {
  return async (request: Request) => {
    if (!isSameOrigin(request)) return jsonError(403, "bad_origin");
    const { user } = await getUser();
    if (!user) return jsonError(401, "unauthorized");
    if (!(await rateLimit(`${name}:${user.id}`, limit.max, limit.windowSec))) return jsonError(429, "too_many_requests");

    const raw = await request.json().catch(() => ({}));
    const parsed = schema.safeParse(raw);
    if (!parsed.success) return jsonError(400, "invalid_input");

    try {
      const result = await handler({ user, body: parsed.data, admin: createAdminClient() });
      return NextResponse.json(result ?? { ok: true }, { headers: { "Cache-Control": "no-store" } });
    } catch (err) {
      // Erro lançado pela própria rota: respeita o status escolhido (antes, um código que também está
      // em BUSINESS_ERRORS — ex.: 404 not_owner, 403 region_locked — virava 409).
      if (err instanceof HttpError) return jsonError(err.status, err.code);
      const msg = err instanceof Error ? err.message : typeof err === "object" && err && "message" in err ? String((err as { message: unknown }).message) : "";
      const code = [...BUSINESS_ERRORS].find((c) => msg.includes(c));
      if (code) return jsonError(409, code);
      // Pedidos simultâneos repetidos batem na chave única do banco: é "já feito", não erro interno.
      if (/duplicate key value|unique constraint|23505/i.test(msg)) return jsonError(409, "already_claimed");
      console.error(`[${name}]`, err);
      return jsonError(500, "internal_error");
    }
  };
}

export class HttpError extends Error {
  constructor(public status: number, public code: string) {
    super(code);
  }
}

/** Executa uma RPC e lança se der erro. */
export async function rpc<T = unknown>(admin: ReturnType<typeof createAdminClient>, fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin.rpc(fn, args as never);
  if (error) throw new Error(error.message);
  return data as T;
}
