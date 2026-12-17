// Account deletion, kept free of Supabase imports so it can be tested with fakes
// (handler_test.ts). index.ts wires it to the real admin client.

export interface Deps {
  /** Verifies a user access token with Supabase Auth; null when invalid or expired. */
  getUser(jwt: string): Promise<{ id: string } | null>;
  /** Up to 100 entries directly inside `prefix` of `bucket`: files and sub-folders. */
  listFiles(bucket: string, prefix: string): Promise<StorageEntry[]>;
  removeFiles(bucket: string, paths: string[]): Promise<void>;
  /** Deletes the auth user; every GOTI table cascades from it. */
  deleteUser(id: string): Promise<void>;
}

export interface StorageEntry {
  name: string;
  folder: boolean;
}

/** Buckets whose objects live under `<user id>/…` (supabase/migrations/*storage* and
 * *community*). Activity photos sit one level deeper: `<user id>/<activity id>/…`. */
export const userBuckets = ["avatars", "activity-photos"];

/** Removes everything under `prefix`, folders included. Gives up (throws) rather than
 * loop forever if objects don't go away. */
async function deleteTree(deps: Deps, bucket: string, prefix: string, depth = 0): Promise<void> {
  if (depth > 4) throw new Error(`storage tree too deep under ${prefix}`);
  for (let page = 0; page < 1000; page++) {
    const entries = await deps.listFiles(bucket, prefix);
    if (entries.length === 0) return;
    const files = entries.filter((e) => !e.folder).map((e) => `${prefix}/${e.name}`);
    if (files.length > 0) await deps.removeFiles(bucket, files);
    for (const f of entries.filter((e) => e.folder)) {
      await deleteTree(deps, bucket, `${prefix}/${f.name}`, depth + 1);
    }
    if (entries.length < 100) return;
  }
  throw new Error(`could not empty ${bucket}/${prefix}`);
}

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const header = req.headers.get("Authorization") ?? "";
  const match = /^Bearer\s+(.+)$/i.exec(header);
  if (!match) return json(401, { error: "missing_token" });

  const user = await deps.getUser(match[1]).catch(() => null);
  if (!user) return json(401, { error: "invalid_token" });

  let body: unknown = null;
  try {
    body = await req.json();
  } catch {
    // fall through: confirmation missing
  }
  if ((body as { confirm?: unknown } | null)?.confirm !== "DELETE") {
    return json(400, { error: "confirmation_required" });
  }

  try {
    // Storage objects aren't removed by the database cascade, so they go first. If
    // this fails, the account is left intact and the client reports the failure.
    for (const bucket of userBuckets) {
      await deleteTree(deps, bucket, user.id);
    }
    await deps.deleteUser(user.id);
  } catch (e) {
    console.error("delete-account failed", { user: user.id, error: String(e) });
    return json(500, { error: "deletion_failed" });
  }
  return json(200, { deleted: true });
}
