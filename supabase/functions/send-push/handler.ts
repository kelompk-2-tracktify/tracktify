type Env = (name: string) => string | undefined;
type Device = { id: string; firebase_installation_id: string; updated_at: string };
const project = "tracktify-f0b5f";
const oauthUrl = "https://oauth2.googleapis.com/token";
const scope = "https://www.googleapis.com/auth/firebase.messaging";
const encoder = new TextEncoder();
const uuid = /^[\da-f]{8}-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}$/i;

// Lock-screen copy must never interpolate inbox content or account details.
const messages = new Map<string, [string, string]>([
  ["deadline_1d", ["Pengingat satu hari", "Tenggat tugas tinggal satu hari."]],
  ["deadline_12h", ["Pengingat 12 jam", "Tenggat tugas tinggal 12 jam."]],
  ["deadline_1h", ["Jam terakhir", "Segera selesaikan tugas sebelum tenggat."]],
  ["deadline_weekly", ["Pengingat mingguan", "Periksa tugas yang mendekati tenggat mingguan."]],
  ["invited", ["Undangan proyek", "Ada undangan proyek untukmu."]],
  ["invite_accepted", ["Undangan diterima", "Seorang anggota telah menerima undangan proyek."]],
  ["project_completed", ["Proyek selesai", "Sebuah proyek telah ditandai selesai."]],
  ["task_completed", ["Subtugas selesai", "Sebuah subtugas telah ditandai selesai."]],
  ["member_left", ["Anggota keluar", "Seorang anggota telah meninggalkan proyek."]],
  ["member_removed", ["Keanggotaan berakhir", "Keanggotaanmu dalam sebuah proyek telah berakhir."]],
  ["task_created", ["Subtugas baru", "Sebuah subtugas telah ditambahkan."]],
  ["project_deleted", ["Proyek dihapus", "Sebuah proyek telah dihapus."]],
  ["task_deleted", ["Subtugas dihapus", "Sebuah subtugas telah dihapus."]],
  ["project_edited", ["Proyek diperbarui", "Detail sebuah proyek telah berubah."]],
  ["task_edited", ["Subtugas diperbarui", "Detail sebuah subtugas telah berubah."]],
]);

function base64url(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

async function authorized(actual: string | null, expected?: string) {
  if (!actual || !expected) return false;
  const digest = async (s: string) => new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(s)));
  const [a, b] = await Promise.all([digest(actual), digest(expected)]);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function accessToken(env: Env, http: typeof fetch) {
  const account = JSON.parse(env("FIREBASE_SERVICE_ACCOUNT_JSON") ?? "{}");
  const der = account.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(der), c => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const encode = (value: object) => base64url(encoder.encode(JSON.stringify(value)));
  const unsigned = encode({ alg: "RS256", typ: "JWT" }) + "." +
    encode({ iss: account.client_email, scope, aud: oauthUrl, iat: now, exp: now + 3600 });
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, encoder.encode(unsigned));
  const response = await http(oauthUrl, { method: "POST", signal: AbortSignal.timeout(10000),
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: unsigned + "." + base64url(new Uint8Array(signature)) }) });
  if (!response.ok) throw new Error("oauth");
  const result = await response.json();
  if (!result.access_token) throw new Error("oauth");
  return result.access_token as string;
}

// Injectable transport keeps tests offline, including the OAuth exchange.
export function createHandler(env: Env, http: typeof fetch = fetch, authorize = accessToken) {
  return async (request: Request): Promise<Response> => {
    if (request.method !== "POST") return new Response(null, { status: 405 });
    if (!await authorized(request.headers.get("x-tracktify-webhook-secret"), env("TRACKTIFY_WEBHOOK_SECRET"))) {
      return new Response(null, { status: 401 });
    }
    const event = await request.json().catch(() => null);
    const row = event?.record;
    const copy = messages.get(row?.type);
    if (event?.type !== "INSERT" || event.schema !== "public" || event.table !== "notifications" ||
        !uuid.test(row?.id) || !uuid.test(row?.user_id) || !copy) {
      return new Response(null, { status: 400 });
    }
    const notification = { title: copy[0], body: copy[1] };
    const counts = { sent: 0, skipped: 0, invalid: 0, failed: 0 };
    const codes = new Set<string>();
    const key = env("SUPABASE_SERVICE_ROLE_KEY");
    const base = env("SUPABASE_URL");
    if (!base || !key) return new Response(null, { status: 503 });
    async function db(path: string, method = "GET", body?: object) {
      const response = await http(base + "/rest/v1/" + path, { method, signal: AbortSignal.timeout(10000),
        headers: { apikey: key!, Authorization: "Bearer " + key, "Content-Type": "application/json" },
        body: body && JSON.stringify(body) });
      if (!response.ok) throw new Error("database");
      return response;
    }
    let credential: Promise<string> | undefined;
    async function deliver(device: Device) {
      const claim = { p_notification: row.id, p_device: device.id, p_claim: crypto.randomUUID() };
      const finish = (sent: boolean) => db("rpc/finish_push_delivery", "POST", { ...claim, p_sent: sent });
      let claimed = false;
      try {
        const state = await (await db("rpc/claim_push_delivery", "POST",
          { ...claim, p_user: row.user_id, p_fid: device.firebase_installation_id })).json();
        if (state === "skip") { counts.skipped++; return; }
        if (state !== "send") throw new Error("busy");
        claimed = true;
        credential ??= authorize(env, http);
        const bearer = await credential;
        const response = await http("https://fcm.googleapis.com/v1/projects/" + project + "/messages:send", {
          method: "POST", signal: AbortSignal.timeout(15000),
          headers: { Authorization: "Bearer " + bearer, "Content-Type": "application/json" },
          body: JSON.stringify({ message: { fid: device.firebase_installation_id,
            notification,
            data: { notification_id: row.id, type: row.type }, android: { notification: { tag: row.id } } } }),
        });
        if (response.ok) { await finish(true); counts.sent++; return; }
        const error = (await response.json().catch(() => ({}))).error;
        const code = error?.details?.find((d: Record<string, unknown>) =>
          d["@type"] === "type.googleapis.com/google.firebase.fcm.v1.FcmError")?.errorCode;
        if (code === "UNREGISTERED") {
          const filters = new URLSearchParams({ id: "eq." + device.id, user_id: "eq." + row.user_id,
            firebase_installation_id: "eq." + device.firebase_installation_id, updated_at: "eq." + device.updated_at });
          await db("push_devices?" + filters, "DELETE");
          await finish(true); counts.invalid++; return;
        }
        codes.add("FCM_" + response.status);
        throw new Error("delivery");
      } catch (error) {
        counts.failed++;
        const reason = error instanceof Error ? error.message : "";
        codes.add(["oauth","database","busy","delivery"].includes(reason) ? reason : "transport");
        if (claimed) await finish(false).catch(() => {});
      }
    }
    try {
      let after = "";
      while (true) {
        const filters = new URLSearchParams({ user_id: "eq." + row.user_id,
          select: "id,firebase_installation_id,updated_at", order: "id.asc", limit: "100" });
        if (after) filters.set("id", "gt." + after);
        const devices: Device[] = await (await db("push_devices?" + filters)).json();
        for (let i = 0; i < devices.length; i += 8) {
          await Promise.all(devices.slice(i, i + 8).map(deliver));
        }
        if (!devices.length) break;
        after = devices[devices.length - 1].id;
      }
    } catch { counts.failed++; codes.add("database"); }
    const summary = { ...counts, codes: [...codes] };
    console.info("send-push", JSON.stringify(summary));
    return Response.json(summary, { status: counts.failed ? 503 : 200 });
  };
}
