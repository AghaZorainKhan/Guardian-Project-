import { push } from "./push.ts";
const url = Deno.env.get("SUPABASE_URL")!;
const key = (kind: string, fallback: string) =>
  JSON.parse(Deno.env.get("SUPABASE_" + kind + "_KEYS") || "{}").default ||
  Deno.env.get(fallback)!;
const client = key("PUBLISHABLE", "SUPABASE_ANON_KEY");
const server = key("SECRET", "SUPABASE_SERVICE_ROLE_KEY");
const headers = {
  "Cache-Control": "private, no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
};
const reply = (body: unknown, status = 200) =>
  Response.json(body, { status, headers });
const date = (ts: number) => new Date(ts * 1000).toUTCString();
Deno.serve(async (req) => {
  try {
    const uri = new URL(req.url);
    const op = uri.pathname.split("/").pop();
    if (req.method === "GET" && op === "health") {
      return reply({ service: "Guardian", version: 3 });
    }
    const view = req.method === "GET" && op === "watch";
    if (!view && req.method !== "POST") return reply({}, 405);
    const raw = view ? "{}" : await req.text();
    if (raw.length > 8192) return reply({}, 413);
    const payload = view
      ? { token: uri.searchParams.get("t") }
      : JSON.parse(raw);
    if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
      return reply({}, 400);
    }
    let actor = null, mail = null, display_name = null;
    if (op !== "watch") {
      const authorization = req.headers.get("authorization") || "";
      if (!authorization.startsWith("Bearer ")) return reply({}, 401);
      const auth = await fetch(url + "/auth/v1/user", {
        headers: { apikey: client, authorization },
      });
      if (!auth.ok) return reply({}, 401);
      const user = await auth.json();
      if (!user.id || !user.email || !user.email_confirmed_at) {
        return reply({}, 403);
      }
      actor = user.id;
      mail = user.email;
      display_name = String(user.user_metadata?.display_name ?? "").replace(
        /[\p{C}]/gu,
        " ",
      ).slice(0, 60);
    }
    const res = await fetch(url + "/rest/v1/rpc/guardian_api", {
      method: "POST",
      headers: {
        apikey: server,
        "Content-Type": "application/json",
        ...(server.startsWith("eyJ")
          ? { Authorization: "Bearer " + server }
          : {}),
      },
      body: JSON.stringify({ op, actor, mail, display_name, payload }),
    });
    if (!res.ok) {
      return view
        ? new Response("Journey unavailable or expired.", {
          status: 404,
          headers,
        })
        : reply({}, 400);
    }
    const data = await res.json();
    if (op === "sos") {
      const devices = data.outbox.filter((d: { device: string }) => d.device);
      const queued = devices.length ? await push(devices).catch(() => 0) : 0;
      return reply({ inboxes: data.outbox.length, queued });
    }
    if (view) {
      const status = data.status === "active" && data.due * 1000 < Date.now()
        ? "Check-in overdue"
        : data.status;
      const point = data.seen
        ? "Last fix " + date(data.seen) + "\nhttps://maps.google.com/?q=" +
          data.lat + "," + data.lon
        : "No location available.";
      return new Response(
        [
          "Guardian • Private journey",
          "Destination " + String(data.destination).replace(/[\p{C}]/gu, " "),
          status,
          "Due " + date(data.due),
          point,
          "Check the UTC time. Refresh manually if automatic updates stop. Keep this link private.",
        ].join("\n\n"),
        { headers: data.status === "active" ? { ...headers, Refresh: "15" } : headers },
      );
    }
    return reply(data);
  } catch {
    return reply({}, 400);
  }
});
