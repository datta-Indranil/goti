import { deepStrictEqual as assertEquals } from "node:assert";
import { type Deps, handle } from "./handler.ts";

const UID = "11111111-1111-4111-8111-111111111111";

function fakes(
  opts: { files?: number; photos?: number; failStorage?: boolean; failDelete?: boolean } = {},
) {
  // One map per bucket: path -> contents.
  const buckets = new Map<string, Map<string, string>>([
    ["avatars", new Map()],
    ["activity-photos", new Map()],
  ]);
  const store = buckets.get("avatars")!;
  const photos = buckets.get("activity-photos")!;
  for (let i = 0; i < (opts.files ?? 2); i++) store.set(`${UID}/avatar-${i}.jpg`, "x");
  store.set("someone-else/avatar.jpg", "x");
  for (let i = 0; i < (opts.photos ?? 0); i++) {
    photos.set(`${UID}/activity-${i % 3}/photo-${i}.jpg`, "x");
  }
  photos.set("someone-else/activity-0/photo.jpg", "x");
  const deleted: string[] = [];
  const deps: Deps = {
    getUser: (jwt) => Promise.resolve(jwt === "good" ? { id: UID } : null),
    listFiles: (bucket, prefix) => {
      if (opts.failStorage) return Promise.reject(new Error("storage down"));
      // Like Supabase: direct children only, sub-folders as entries, sorted by name.
      const children = new Map<string, boolean>();
      for (const k of buckets.get(bucket)!.keys()) {
        if (!k.startsWith(`${prefix}/`)) continue;
        const rest = k.slice(prefix.length + 1);
        const slash = rest.indexOf("/");
        if (slash < 0) children.set(rest, false);
        else children.set(rest.slice(0, slash), true);
      }
      const entries = [...children.entries()]
        .sort(([a], [b]) => a.localeCompare(b))
        .slice(0, 100)
        .map(([name, folder]) => ({ name, folder }));
      return Promise.resolve(entries);
    },
    removeFiles: (bucket, paths) => {
      paths.forEach((p) => buckets.get(bucket)!.delete(p));
      return Promise.resolve();
    },
    deleteUser: (id) => {
      if (opts.failDelete) return Promise.reject(new Error("auth down"));
      deleted.push(id);
      return Promise.resolve();
    },
  };
  return { deps, store, photos, deleted };
}

function post(body: unknown, token: string | null = "good"): Request {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request("http://localhost/delete-account", {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
}

Deno.test("deletes storage objects, then the user", async () => {
  const f = fakes({ files: 3 });
  const res = await handle(post({ confirm: "DELETE" }), f.deps);
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { deleted: true });
  assertEquals(f.deleted, [UID]);
  assertEquals([...f.store.keys()], ["someone-else/avatar.jpg"], "other users' files untouched");
});

Deno.test("pages through more than 100 objects", async () => {
  const f = fakes({ files: 250 });
  const res = await handle(post({ confirm: "DELETE" }), f.deps);
  assertEquals(res.status, 200);
  assertEquals(f.store.size, 1);
});

Deno.test("removes activity photos in per-activity folders", async () => {
  const f = fakes({ photos: 230 });
  const res = await handle(post({ confirm: "DELETE" }), f.deps);
  assertEquals(res.status, 200);
  assertEquals([...f.photos.keys()], ["someone-else/activity-0/photo.jpg"]);
  assertEquals(f.deleted, [UID]);
});

Deno.test("refuses without a valid session", async () => {
  const f = fakes();
  assertEquals((await handle(post({ confirm: "DELETE" }, null), f.deps)).status, 401);
  assertEquals((await handle(post({ confirm: "DELETE" }, "forged"), f.deps)).status, 401);
  assertEquals(f.deleted, []);
});

Deno.test("requires the explicit confirmation", async () => {
  const f = fakes();
  assertEquals((await handle(post({}), f.deps)).status, 400);
  assertEquals((await handle(post({ confirm: "delete" }), f.deps)).status, 400);
  const notJson = new Request("http://localhost/", {
    method: "POST",
    headers: { Authorization: "Bearer good" },
    body: "nope",
  });
  assertEquals((await handle(notJson, f.deps)).status, 400);
  assertEquals(f.deleted, []);
});

Deno.test("a storage failure leaves the account intact", async () => {
  const f = fakes({ failStorage: true });
  const res = await handle(post({ confirm: "DELETE" }), f.deps);
  assertEquals(res.status, 500);
  assertEquals(f.deleted, []);
});

Deno.test("an auth failure is reported, not hidden", async () => {
  const f = fakes({ failDelete: true });
  assertEquals((await handle(post({ confirm: "DELETE" }), f.deps)).status, 500);
});

Deno.test("only POST (and CORS preflight)", async () => {
  const f = fakes();
  const get = new Request("http://localhost/", { method: "GET" });
  assertEquals((await handle(get, f.deps)).status, 405);
  const pre = new Request("http://localhost/", { method: "OPTIONS" });
  assertEquals((await handle(pre, f.deps)).status, 204);
});
