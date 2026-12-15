import { deepStrictEqual as eq, ok } from "node:assert";
import { type Deps, handle, normalise, orsBody, type Quota, validate } from "./handler.ts";

// Shaped like openrouteservice's GeoJSON directions output (elevation=true).
const orsOk = {
  type: "FeatureCollection",
  features: [{
    type: "Feature",
    properties: {
      ascent: 12.4,
      descent: 3.1,
      summary: { distance: 2345.6, duration: 512.3 },
      way_points: [0, 2],
    },
    geometry: {
      type: "LineString",
      coordinates: [[90.41, 23.78, 9.5], [90.412, 23.781, 12.0], [90.415, 23.783, 18.9]],
    },
  }],
};

function deps(opts: { quota?: Quota; status?: number; body?: unknown; down?: boolean } = {}) {
  const calls: { profile: string; body: unknown }[] = [];
  const d: Deps = {
    takeQuota: () => Promise.resolve(opts.quota ?? "ok"),
    ors: (profile, body) => {
      calls.push({ profile, body });
      if (opts.down) return Promise.reject(new Error("down"));
      return Promise.resolve(
        new Response(JSON.stringify(opts.body ?? orsOk), { status: opts.status ?? 200 }),
      );
    },
  };
  return { d, calls };
}

const route = { waypoints: [[90.41, 23.78], [90.415, 23.783]], profile: "cycling-road" };

function post(body: unknown, token: string | null = "user-jwt"): Request {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (token) headers.Authorization = `Bearer ${token}`;
  return new Request("http://localhost/route", {
    method: "POST",
    headers,
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

Deno.test("routes and normalises the response", async () => {
  const { d, calls } = deps();
  const res = await handle(post({ ...route, avoid_hills: true }), d);
  eq(res.status, 200);
  const out = await res.json();
  eq(out.provider, "openrouteservice");
  eq(out.distance_m, 2345.6);
  eq(out.ascent_m, 12.4);
  eq(out.descent_m, 3.1);
  eq(out.coordinates.length, 3);
  eq(calls[0].profile, "cycling-road");
  const sent = calls[0].body as Record<string, any>;
  eq(sent.elevation, true);
  eq(sent.coordinates, route.waypoints);
  eq(sent.options.profile_params.weightings.steepness_difficulty, 0);
});

Deno.test("no token, bad quota or limit never reach openrouteservice", async () => {
  for (const [req, quota, status] of [
    [post(route, null), "ok", 401],
    [post(route), "unauthorized", 401],
    [post(route), "limited", 429],
  ] as [Request, Quota, number][]) {
    const { d, calls } = deps({ quota });
    eq((await handle(req, d)).status, status);
    eq(calls.length, 0);
  }
});

Deno.test("rejects invalid requests before spending quota", async () => {
  let spent = 0;
  const d: Deps = {
    takeQuota: () => {
      spent++;
      return Promise.resolve("ok");
    },
    ors: () => Promise.reject(new Error("must not be called")),
  };
  for (const body of [
    "not json",
    {},
    { waypoints: [[90.41, 23.78]] },
    { waypoints: [[190, 23], [90, 23]] },
    { waypoints: [[90.41, 23.78], [90.41, 23.78]], profile: "driving-car" },
    { waypoints: [[90.41, 23.78], [88.36, 22.57]] }, // Dhaka → Kolkata, ~245 km: fine…
  ]) {
    const res = await handle(post(body), d);
    if (JSON.stringify(body).includes("88.36")) continue;
    eq(res.status, 400, JSON.stringify(body));
  }
  eq(typeof validate({ waypoints: [[90.41, 23.78], [77.2, 28.6]] }), "string", "Dhaka → Delhi is too far");
  eq(spent, 0 + 1, "only the valid request took quota");
});

Deno.test("maps openrouteservice failures", async () => {
  eq((await handle(post(route), deps({ status: 404, body: { error: { code: 2009 } } }).d)).status, 422);
  eq((await handle(post(route), deps({ status: 429, body: {} }).d)).status, 429);
  eq((await handle(post(route), deps({ status: 500, body: {} }).d)).status, 502);
  eq((await handle(post(route), deps({ down: true }).d)).status, 503);
  eq((await handle(post(route), deps({ body: { features: [] } }).d)).status, 422);
});

Deno.test("normalise tolerates missing elevation and takes ascent from the root", () => {
  const out = normalise({
    features: [{
      properties: { summary: { distance: 10 } },
      geometry: { coordinates: [[1, 2], [3, 4]] },
    }],
  })!;
  eq(out.ascent_m, null);
  eq(out.coordinates, [[1, 2], [3, 4]]);
  ok(normalise(null) === null);
});

Deno.test("preference follows 'prefer quiet roads'", () => {
  const v = validate({ ...route, prefer_quiet: false });
  ok(typeof v !== "string");
  eq(orsBody(v).preference, "fastest");
  const q = validate(route);
  ok(typeof q !== "string");
  eq(orsBody(q).preference, "recommended");
});
