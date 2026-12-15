// Road routing for GOTI. The app sends waypoints; this function checks the caller's
// quota with their own token, calls openrouteservice with a key that never leaves the
// server, and returns one normalised format:
//   { provider, distance_m, ascent_m, descent_m, duration_s, coordinates: [[lon, lat, ele]] }
// No Supabase imports here, so it can be tested with fakes (handler_test.ts).

export type Quota = "ok" | "limited" | "unauthorized";

export interface Deps {
  /** Records one request against the caller's quota (public.take_routing_quota). */
  takeQuota(jwt: string): Promise<Quota>;
  /** POSTs to openrouteservice; the key is added by the caller of handle(). */
  ors(profile: string, body: unknown): Promise<Response>;
}

export const profiles = ["cycling-regular", "cycling-road", "cycling-mountain", "cycling-electric"];
export const maxWaypoints = 25;
/** Straight-line span of one request. Longer plans are routed leg by leg by the app. */
export const maxSpanKm = 300;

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

function haversineKm(a: number[], b: number[]): number {
  const r = 6371.0088;
  const rad = Math.PI / 180;
  const dLat = (b[1] - a[1]) * rad;
  const dLon = (b[0] - a[0]) * rad;
  const s = Math.sin(dLat / 2) ** 2 +
    Math.cos(a[1] * rad) * Math.cos(b[1] * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * r * Math.asin(Math.sqrt(s));
}

interface RouteRequest {
  waypoints: number[][];
  profile: string;
  avoid_hills: boolean;
  prefer_quiet: boolean;
}

/** Returns the request, or an error message for a 400. */
export function validate(body: unknown): RouteRequest | string {
  if (typeof body !== "object" || body === null) return "body must be a JSON object";
  const b = body as Record<string, unknown>;
  const w = b.waypoints;
  if (!Array.isArray(w) || w.length < 2 || w.length > maxWaypoints) {
    return `waypoints must hold 2 to ${maxWaypoints} [lon, lat] pairs`;
  }
  for (const p of w) {
    if (
      !Array.isArray(p) || p.length !== 2 ||
      typeof p[0] !== "number" || typeof p[1] !== "number" ||
      !Number.isFinite(p[0]) || !Number.isFinite(p[1]) ||
      Math.abs(p[0]) > 180 || Math.abs(p[1]) > 90
    ) return "each waypoint must be [lon, lat] in degrees";
  }
  let span = 0;
  for (let i = 1; i < w.length; i++) span += haversineKm(w[i - 1], w[i]);
  if (span > maxSpanKm) return `waypoints may span at most ${maxSpanKm} km per request`;
  const profile = b.profile ?? "cycling-regular";
  if (typeof profile !== "string" || !profiles.includes(profile)) return "unknown profile";
  return {
    waypoints: w as number[][],
    profile,
    avoid_hills: b.avoid_hills === true,
    prefer_quiet: b.prefer_quiet !== false,
  };
}

/** The openrouteservice request body for a validated request. */
export function orsBody(r: RouteRequest): Record<string, unknown> {
  return {
    coordinates: r.waypoints,
    elevation: true,
    instructions: false,
    preference: r.prefer_quiet ? "recommended" : "fastest",
    options: {
      avoid_features: ["ferries"],
      // 0 = novice (avoids steep climbs) … 3 = pro.
      profile_params: { weightings: { steepness_difficulty: r.avoid_hills ? 0 : 2 } },
    },
  };
}

/** Normalises an openrouteservice GeoJSON directions response. */
export function normalise(geo: unknown): Record<string, unknown> | null {
  const f = (geo as { features?: unknown[] })?.features?.[0] as
    | { geometry?: { coordinates?: number[][] }; properties?: Record<string, unknown> }
    | undefined;
  const coords = f?.geometry?.coordinates;
  if (!Array.isArray(coords) || coords.length < 2) return null;
  const props = f?.properties ?? {};
  const summary = (props.summary ?? {}) as Record<string, unknown>;
  const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : null);
  return {
    provider: "openrouteservice",
    distance_m: num(summary.distance) ?? 0,
    duration_s: num(summary.duration),
    // In GeoJSON output, ascent and descent sit at the root of the properties.
    ascent_m: num(props.ascent),
    descent_m: num(props.descent),
    coordinates: coords.map((c) => c.slice(0, 3)),
  };
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  const m = /^Bearer\s+(.+)$/i.exec(req.headers.get("Authorization") ?? "");
  if (!m) return json(401, { error: "sign_in_required" });

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return json(400, { error: "invalid_json" });
  }
  const r = validate(body);
  if (typeof r === "string") return json(400, { error: "invalid_request", detail: r });

  const quota = await deps.takeQuota(m[1]).catch(() => "unauthorized" as Quota);
  if (quota === "unauthorized") return json(401, { error: "sign_in_required" });
  if (quota === "limited") return json(429, { error: "rate_limited" });

  let res: Response;
  try {
    res = await deps.ors(r.profile, orsBody(r));
  } catch (e) {
    console.error("openrouteservice unreachable", String(e));
    return json(503, { error: "routing_unavailable" });
  }
  if (res.status === 429) return json(429, { error: "rate_limited" });
  const payload = await res.json().catch(() => null);
  if (res.status === 404 || res.status === 400) {
    // 2009: route not found; 2010: no routable point near a waypoint.
    const code = (payload as { error?: { code?: number } })?.error?.code;
    console.info("no route", code);
    return json(422, { error: "no_route", code });
  }
  if (!res.ok) {
    console.error("openrouteservice error", res.status);
    return json(502, { error: "routing_failed" });
  }
  const out = normalise(payload);
  if (!out) return json(422, { error: "no_route" });
  return json(200, out);
}
