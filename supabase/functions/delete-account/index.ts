// Supabase Edge Function: deletes the calling user's account and all their data.
//
// The server-side secret key is read from the environment Supabase provides to Edge
// Functions. It never appears in the app (docs/SECURITY_PRIVACY.md).
//
// Deploy: supabase functions deploy delete-account
import { createClient } from "npm:@supabase/supabase-js@2";
import { handle } from "./handler.ts";

function secretKey(): string {
  // New projects: SUPABASE_SECRET_KEYS = {"default": "sb_secret_…"}. Older projects
  // still provide the legacy service-role key (deprecated by Supabase in 2027).
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) {
    try {
      const parsed = JSON.parse(keys) as Record<string, string>;
      if (parsed.default) return parsed.default;
    } catch {
      // fall back below
    }
  }
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!legacy) throw new Error("No server-side key in the function environment");
  return legacy;
}

const admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKey(), {
  auth: { persistSession: false, autoRefreshToken: false },
});

Deno.serve((req) =>
  handle(req, {
    async getUser(jwt) {
      const { data, error } = await admin.auth.getUser(jwt);
      return error || !data.user ? null : { id: data.user.id };
    },
    async listFiles(bucket, prefix) {
      const { data, error } = await admin.storage.from(bucket).list(prefix, { limit: 100 });
      if (error) throw error;
      // Folders are listed with a null id.
      return (data ?? []).map((f) => ({ name: f.name, folder: f.id === null }));
    },
    async removeFiles(bucket, paths) {
      const { error } = await admin.storage.from(bucket).remove(paths);
      if (error) throw error;
    },
    async deleteUser(id) {
      const { error } = await admin.auth.admin.deleteUser(id);
      if (error) throw error;
    },
  })
);
