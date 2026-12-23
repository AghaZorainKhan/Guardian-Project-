import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";
test("Guardian network on disposable PostgreSQL", async (t) => {
  const db = new PGlite();
  const [a, b, c] = Array.from({ length: 3 }, () => crypto.randomUUID());
  await db.exec(
    `create role anon; create role authenticated; create role service_role bypassrls;
 create schema auth; create table auth.users(id uuid primary key);
 insert into auth.users values ('${a}'),('${b}'),('${c}'); begin;
 ${
      readFileSync(
        new URL(
          "./migrations/20261223045157_guardian_network.sql",
          import.meta.url,
        ),
        "utf8",
      )
    }
 commit; set role authenticated;`,
  );
  const call = async (op, id, p = {}) =>
    (await db.query("select public.guardian_api($1,$2,$3,$4,$5) as r", [
      op,
      id,
      id + "@example.invalid",
      "Demo",
      JSON.stringify(p),
    ])).rows[0].r;
  await t.test("no direct access", async () => {
    await assert.rejects(call("profile", a));
    await assert.rejects(db.query("select * from guardian.trips"));
  });
  await db.exec("set role service_role");
  await t.test("single use invitation bound to email", async () => {
    const invite = await call("invite", a, { email: b + "@example.invalid" });
    await assert.rejects(call("accept", c, invite));
    await call("accept", b, invite);
    await assert.rejects(call("accept", b, invite));
    assert.equal((await call("circle", a)).contacts[0].selected, false);
  });
  await t.test("only selected contacts get SOS", async () => {
    await assert.rejects(call("sos", a, { ids: [b] }));
    await call("select", a, { id: b, selected: true });
    await call("sos", a, { ids: [b, b, c] });
    assert.equal((await call("inbox", b)).items.length, 1);
    assert.equal((await call("inbox", c)).items.length, 0);
    await call("remove", b, { id: a, leave: true });
    assert.equal((await call("circle", a)).contacts.length, 0);
  });
  await t.test("journey access and termination", async () => {
    const trip = await call("start", a, { destination: "Campus", minutes: 10 });
    const point = { ...trip, lat: 25, lon: 68 };
    await assert.rejects(call("update", b, point));
    await assert.rejects(call("update", a, { ...point, lat: 99 }));
    await call("update", a, point);
    const watch = () => call("watch", null, { token: trip.token });
    assert.equal((await watch()).lat, 25);
    assert.equal((await watch()).writer, undefined);
    await call("finish", a, { ...trip, status: "arrived" });
    assert.equal((await watch()).lat, null);
    await assert.rejects(call("update", a, point));
  });
  await t.test("reports and rate limits", async () => {
    const p = { area: "Campus", category: "Flooding" };
    await call("report", a, p);
    await assert.rejects(call("report", a, p));
    assert.equal((await call("feed", c)).items.length, 1);
  });
  await db.close();
});
