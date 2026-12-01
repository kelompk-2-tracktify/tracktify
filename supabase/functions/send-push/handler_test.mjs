import test from "node:test";
import assert from "node:assert/strict";
import { createHandler } from "./handler.ts";

const event = { type: "INSERT", schema: "public", table: "notifications",
  record: { id: "a0000000-0000-4000-8000-000000000001", user_id: "b0000000-0000-4000-8000-000000000002",
    type: "invited", title: "Private title", body: "Private body" } };

function fixture(fids = [], fail = {}) {
  // Ephemeral test input; no service account or signed credential is needed.
  const secret = crypto.randomUUID();
  const sent = new Set(), messages = [], removed = [];
  const devices = fids.map((fid, i) => ({id: String(i + 1), firebase_installation_id: fid, updated_at: "2030-01-01"}));
  const http = async (url, options) => {
    const u = new URL(url);
    const body = options.body && JSON.parse(options.body);
    if (u.hostname === "fcm.googleapis.com") {
      messages.push(body.message);
      const code = fail[body.message.fid];
      return code ? Response.json({error: {details: [{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError",errorCode:code}]}},
        {status: code === "UNREGISTERED" ? 404 : 503}) : Response.json({});
    }
    if (u.pathname.endsWith("/push_devices")) {
      assert.equal(u.searchParams.get("user_id"), "eq." + event.record.user_id);
      if (options.method === "DELETE") { removed.push(u.searchParams); return Response.json({}); }
      return Response.json(u.searchParams.has("id") ? [] : devices);
    }
    if (u.pathname.endsWith("/claim_push_delivery")) return Response.json(sent.has(body.p_device) ? "skip" : "send");
    assert.match(u.pathname, /finish_push_delivery$/);
    if (body.p_sent) sent.add(body.p_device);
    return Response.json(null);
  };
  const fn = createHandler(k => ({TRACKTIFY_WEBHOOK_SECRET:secret,SUPABASE_URL:"http://localhost",SUPABASE_SERVICE_ROLE_KEY:"test"})[k], http, async () => "test");
  function call(payload = event, header = secret) {
    return fn(new Request("http://localhost", {method:"POST", headers: header ? {"x-tracktify-webhook-secret": header} : {},
      body:JSON.stringify(payload)}));
  }
  return {call, messages, removed};
}

test("requires secret and the exact insert event", async () => {
  const {call} = fixture();
  assert.equal((await call(event, null)).status, 401);
  assert.equal((await call(event, "incorrect")).status, 401);
  for (const change of [{type:"UPDATE"}, {schema:"private"}, {table:"profiles"}, {record:{}}]) {
    assert.equal((await call({...event, ...change})).status, 400);
  }
});
test("no recipients is a successful no-op", async () => {
  const f = fixture();
  assert.equal((await (await f.call()).json()).sent, 0);
  assert.deepEqual(f.messages, []);
});
test("all FIDs receive private-safe invitation copy; replay skips completed devices", async () => {
  const f = fixture(["first","second"]);
  assert.equal((await (await f.call()).json()).sent, 2);
  assert.equal((await (await f.call()).json()).skipped, 2);
  assert.deepEqual(f.messages.map(m => m.fid), ["first","second"]);
  for (const m of f.messages) {
    assert.equal("token" in m, false);
    assert.deepEqual(m.notification, {title:"Undangan proyek", body:"Ada undangan proyek untukmu."});
    assert.deepEqual(m.data, {notification_id:event.record.id, type:event.record.type});
  }
});
test("each supported event has distinct lock-screen copy and only routing data", async () => {
  const expected = {
    deadline_1d:"Pengingat satu hari", deadline_12h:"Pengingat 12 jam", deadline_1h:"Jam terakhir",
    deadline_weekly:"Pengingat mingguan", invited:"Undangan proyek", invite_accepted:"Undangan diterima",
    project_completed:"Proyek selesai", task_completed:"Subtugas selesai", member_left:"Anggota keluar",
    member_removed:"Keanggotaan berakhir", task_created:"Subtugas baru", project_deleted:"Proyek dihapus",
    task_deleted:"Subtugas dihapus", project_edited:"Proyek diperbarui", task_edited:"Subtugas diperbarui",
  };
  const bodies = new Set();
  for (const [type,title] of Object.entries(expected)) {
    const f = fixture(["first"]);
    assert.equal((await f.call({...event, record:{...event.record,type}})).status, 200);
    const [message] = f.messages;
    assert.equal(message.notification.title, title);
    assert.ok(message.notification.body);
    assert.doesNotMatch(JSON.stringify(message), /Private title|Private body/);
    assert.deepEqual(message.data, {notification_id:event.record.id,type});
    bodies.add(message.notification.body);
  }
  assert.equal(bodies.size, Object.keys(expected).length);
  const f = fixture(["first"]);
  assert.equal((await f.call({...event, record:{...event.record,type:"unknown"}})).status, 400);
  assert.deepEqual(f.messages, []);
});
test("partial failure preserves successes; only confirmed stale registration is removed", async () => {
  const f = fixture(["gone","busy","ok"], {gone:"UNREGISTERED",busy:"UNAVAILABLE"});
  const r = await f.call();
  assert.equal(r.status, 503);
  const result = await r.json();
  assert.deepEqual([result.invalid,result.failed,result.sent], [1,1,1]);
  assert.equal(f.removed.length, 1);
  assert.equal(f.removed[0].get("firebase_installation_id"), "eq.gone");
  assert.equal(f.removed[0].get("updated_at"), "eq.2030-01-01");
});
