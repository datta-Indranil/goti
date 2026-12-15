// Supabase Edge Function: road routing through openrouteservice.
//
// Secrets (never in the app): ORS_API_KEY, set with `supabase secrets set ORS_API_KEY=…`.
// The quota check runs as the calling user (their token + the publishable key), so this
// function needs no server-side database key at all.
//
// Deploy: supabase functions deploy route
import { createClient } from "npm:@supabase/supabase-js@2";
import { handle } from "./handler.ts";

function publishableKey(): string {
  const keys = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (keys) {
    try {
      const parsed = JSON.parse(keys) as Record<string, string>;
      if (parsed.default) return parsed.default;
    } catch {
      // fall back below
    }
  }
  return Deno.env.get("SUPABASE_ANON_KEY") ?? "";
}

const url = Deno.env.get("SUPABASE_URL")!;
const orsKey = Deno.env.get("ORS_API_KEY") ?? "";
const orsBase = Deno.env.get("ORS_BASE_URL") ?? "https://api.openrouteservice.org";

Deno.serve((req) =>
  handle(req, {
    async takeQuota(jwt) {
      const client = createClient(url, publishableKey(), {
        global: { headers: { Authorization: `Bearer ${jwt}` } },
        auth: { persistSession: false, autoRefreshToken: false },
      });
      const { error } = await client.rpc("take_routing_quota");
      if (!error) return "ok";
      if (error.code === "P0429") return "limited";
      return "unauthorized";
    },
    ors(profile, body) {
      if (!orsKey) return Promise.reject(new Error("ORS_API_KEY is not set"));
      return fetch(`${orsBase}/v2/directions/${profile}/geojson`, {
        method: "POST",
        headers: {
          Authorization: orsKey,
          "Content-Type": "application/json",
          Accept: "application/json, application/geo+json",
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(15000),
      });
    },
  })
);
