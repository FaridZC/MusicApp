// Envía un aviso push (Firebase Cloud Messaging) por cada fila nueva en
// `notifications`. La llama un "Database Webhook" de Supabase (ver README).
//
// Secretos de la función (Supabase > Edge Functions > Secrets):
//   FIREBASE_SERVICE_ACCOUNT: el .json completo de la cuenta de servicio.
//   PUSH_WEBHOOK_SECRET: una clave inventada; el webhook la manda en el
//     encabezado "x-webhook-secret" para que nadie más pueda usar la función.
// SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY ya vienen puestos por Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";

type Notification = {
  id: string;
  user_id: string;
  actor_id: string;
  kind: "follow" | "message" | "like" | "comment" | "listen";
  post_id: string | null;
  conversation_id: string | null;
  body: string | null;
};

const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);
const account = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "{}");

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || req.headers.get("x-webhook-secret") !== secret) {
    return new Response("no autorizado", { status: 401 });
  }
  const payload = await req.json();
  const n = payload.record as Notification | undefined;
  if (payload.type !== "INSERT" || !n) return new Response("ignorado");

  const { data: me } = await db
    .from("profiles")
    .select("push_prefs")
    .eq("id", n.user_id)
    .single();
  if (me?.push_prefs?.[n.kind] === false) return new Response("apagado");

  const { data: tokens } = await db
    .from("push_tokens")
    .select("token")
    .eq("user_id", n.user_id);
  if (!tokens?.length) return new Response("sin celulares");

  const { data: actor } = await db
    .from("profiles")
    .select("username, display_name")
    .eq("id", n.actor_id)
    .single();
  const name = actor?.display_name || actor?.username || "Alguien";
  const { title, body, route } = describe(n, name);

  const access = await accessToken();
  for (const { token } of tokens) {
    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${access}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            notification: { title, body },
            data: { route, kind: n.kind },
            android: {
              priority: "high",
              // Los mensajes de un mismo chat se agrupan en un solo aviso.
              collapse_key: n.conversation_id ?? n.kind,
              notification: {
                channel_id: n.kind === "message" ? "mensajes" : "actividad",
                tag: n.conversation_id ?? undefined,
                icon: "ic_stat_music",
              },
            },
          },
        }),
      },
    );
    // Celular desinstalado o código vencido: se borra.
    if (res.status === 404 || res.status === 400) {
      const err = await res.text();
      if (err.includes("UNREGISTERED") || err.includes("INVALID_ARGUMENT")) {
        await db.from("push_tokens").delete().eq("token", token);
      }
    }
  }
  return new Response("ok");
});

function describe(n: Notification, name: string) {
  switch (n.kind) {
    case "follow":
      return {
        title: "Nuevo seguidor",
        body: `${name} empezó a seguirte`,
        route: `/social/u/${n.actor_id}`,
      };
    case "like":
      return {
        title: "Me gusta",
        body: `A ${name} le gustó tu publicación`,
        route: `/social/p/${n.post_id}`,
      };
    case "comment":
      return {
        title: `${name} comentó`,
        body: n.body ?? "Comentó tu publicación",
        route: `/social/p/${n.post_id}`,
      };
    case "listen":
      return {
        title: "Escuchar juntos",
        body: `${name} te invita a escuchar juntos 🎧`,
        route: `/social/mensajes/${n.conversation_id}`,
      };
    default:
      return {
        title: name,
        body: n.body ?? "Te envió un mensaje",
        route: `/social/mensajes/${n.conversation_id}`,
      };
  }
}

// ── Token de acceso de Google (OAuth con la cuenta de servicio) ──

let cached: { token: string; until: number } | null = null;

async function accessToken(): Promise<string> {
  if (cached && Date.now() < cached.until) return cached.token;
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "RS256", typ: "JWT" };
  const claims = {
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  };
  const enc = (o: unknown) => b64url(new TextEncoder().encode(JSON.stringify(o)));
  const unsigned = `${enc(header)}.${enc(claims)}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const jwt = `${unsigned}.${b64url(new Uint8Array(sig))}`;
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const json = await res.json();
  cached = { token: json.access_token, until: Date.now() + 50 * 60 * 1000 };
  return json.access_token;
}

function pemToDer(pem: string): ArrayBuffer {
  const b64 = pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out.buffer;
}

function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// Fin del archivo (si copias a mano, esta línea marca que llegaste al final).
