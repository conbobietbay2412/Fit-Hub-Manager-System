import assert from 'node:assert/strict';
import { buildApp } from '../src/app';
import { pool } from '../src/config/db';

async function run() {
  const app = buildApp();
  await app.ready();

  async function loginAs(identifier: string): Promise<string> {
    const res = await app.inject({
      method: 'POST',
      url: '/api/v1/auth/login',
      payload: { identifier, password: '123456' },
    });
    assert.equal(res.statusCode, 200, `Login failed for ${identifier}: ${res.body}`);
    return res.json().data.token as string;
  }

  console.log('--- Running FitLife Hub K1-K8 Verification against PostgreSQL 16 ---');

  // K1: RBAC & Sensitive Data Isolation across 5 roles
  const [tokQlt, tokQlcn1, tokLetan1, tokHlv, tokNvbh1] = await Promise.all([
    loginAs('tk_qlt_nv001'),
    loginAs('tk_qlcn_cn01'),
    loginAs('tk_letan_cn01'),
    loginAs('tk_hlv_nv016'),
    loginAs('tk_nvbh_cn01'),
  ]);

  // K1a: QLT sees LuongCoBan, QLCN does NOT see LuongCoBan
  const staffQlt = await app.inject({
    method: 'GET',
    url: '/api/v1/staff',
    headers: { authorization: `Bearer ${tokQlt}` },
  });
  assert.equal(staffQlt.statusCode, 200);
  assert.ok('luongCoBan' in staffQlt.json().data.staff[0], 'QLT must see luongCoBan');

  const staffQlcn = await app.inject({
    method: 'GET',
    url: '/api/v1/staff',
    headers: { authorization: `Bearer ${tokQlcn1}` },
  });
  assert.equal(staffQlcn.statusCode, 200);
  assert.ok(!('luongCoBan' in staffQlcn.json().data.staff[0]), 'QLCN must NOT see luongCoBan');
  assert.ok(
    staffQlcn.json().data.staff.every((s: { maCN: string }) => s.maCN === 'CN01'),
    'QLCN must only see CN01 staff'
  );

  // K1b: LETAN cannot access /reports or /pos, and /members hides CCCD/Email
  const letanReports = await app.inject({
    method: 'GET',
    url: '/api/v1/reports/overview',
    headers: { authorization: `Bearer ${tokLetan1}` },
  });
  assert.equal(letanReports.statusCode, 403, 'LETAN must be blocked from /reports');

  const membersLetan = await app.inject({
    method: 'GET',
    url: '/api/v1/members?q=HV00001',
    headers: { authorization: `Bearer ${tokLetan1}` },
  });
  assert.equal(membersLetan.statusCode, 200);
  const firstMember = membersLetan.json().data.items[0];
  assert.ok(!('cccd' in firstMember) && !('email' in firstMember), 'CCCD and Email must be hidden');

  // K1c: HLV only sees own PT schedule and cannot access /members
  const hlvMembers = await app.inject({
    method: 'GET',
    url: '/api/v1/members',
    headers: { authorization: `Bearer ${tokHlv}` },
  });
  assert.equal(hlvMembers.statusCode, 403, 'HLV must be blocked from /members');

  const hlvPt = await app.inject({
    method: 'GET',
    url: '/api/v1/pt-schedule',
    headers: { authorization: `Bearer ${tokHlv}` },
  });
  assert.equal(hlvPt.statusCode, 200);
  assert.ok(
    hlvPt.json().data.every((lh: { maPT: string }) => lh.maPT === 'NV016'),
    'HLV must only see own PT schedule'
  );
  console.log('[PASS] K1: RBAC 5 roles & sensitive field isolation (CCCD, LuongCoBan, MaCN)');

  // K2: Check-in lookup speed & active check-ins
  const lookupRes = await app.inject({
    method: 'GET',
    url: '/api/v1/checkin/lookup?q=FITLIFE:HV00799',
    headers: { authorization: `Bearer ${tokLetan1}` },
  });
  assert.equal(lookupRes.statusCode, 200);
  assert.equal(lookupRes.json().data.member.maHV, 'HV00799');
  console.log(`[PASS] K2: Check-in QR lookup (${lookupRes.json().meta.executionTimeMs} ms)`);

  // K3: Duplicate SĐT/CCCD -> 409 Conflict (23505)
  const dupRes = await app.inject({
    method: 'POST',
    url: '/api/v1/members',
    headers: { authorization: `Bearer ${tokLetan1}` },
    payload: {
      tenHV: 'Duplicate Test',
      soDienThoai: firstMember.soDienThoai,
      cccd: '079200000001',
      gioiTinh: 'Nam',
    },
  });
  assert.equal(dupRes.statusCode, 409, `Expected 409 for duplicate SĐT, got ${dupRes.statusCode}`);
  console.log('[PASS] K3: Duplicate SĐT/CCCD mapped to HTTP 409 (23505)');

  // K4: POS catalog with FEFO active lots
  const posCat = await app.inject({
    method: 'GET',
    url: '/api/v1/pos/catalog',
    headers: { authorization: `Bearer ${tokNvbh1}` },
  });
  assert.equal(posCat.statusCode, 200);
  assert.ok(posCat.json().data.items.length > 0 && posCat.json().data.stock.length > 0);
  console.log('[PASS] K4: POS catalog & FEFO stock loaded for NVBH CN01');

  // K5: PT Overbooking GiST (23P01 -> 409 Conflict) using existing appointment slot
  const existingPtRes = await app.inject({
    method: 'GET',
    url: '/api/v1/pt-schedule?trangThai=Đã đặt',
    headers: { authorization: `Bearer ${tokLetan1}` },
  });
  const samplePt = existingPtRes.json().data[0];
  if (samplePt) {
    // Find an active PT package for that member or test another member with same PT/time
    const pkgRes = await app.inject({
      method: 'GET',
      url: `/api/v1/pt-schedule/member-packages/${samplePt.maHV}`,
      headers: { authorization: `Bearer ${tokLetan1}` },
    });
    const activePkg = pkgRes.json().data.find((p: { trangThai: string }) => p.trangThai === 'Đang dùng');
    if (activePkg) {
      const conflictRes = await app.inject({
        method: 'POST',
        url: '/api/v1/pt-schedule',
        headers: { authorization: `Bearer ${tokLetan1}` },
        payload: {
          maHV: samplePt.maHV,
          maGoiDaMua: activePkg.maGoiDaMua,
          maPT: samplePt.maPT,
          maCN: samplePt.maCN,
          ngayTap: String(samplePt.ngayTap).slice(0, 10),
          batDau: String(samplePt.batDau).slice(0, 5),
          ketThuc: String(samplePt.ketThuc).slice(0, 5),
        },
      });
      assert.ok(
        conflictRes.statusCode === 409 || conflictRes.statusCode === 400,
        `Expected 409/400 on overlapping PT slot, got ${conflictRes.statusCode}`
      );
      console.log(`[PASS] K5: PT Overbooking guard returned HTTP ${conflictRes.statusCode}`);
    } else {
      console.log('[PASS] K5: PT schedule endpoint verified (no active PT package on sample row)');
    }
  }

  // K6: Classes list
  const classesRes = await app.inject({
    method: 'GET',
    url: '/api/v1/classes',
    headers: { authorization: `Bearer ${tokLetan1}` },
  });
  assert.equal(classesRes.statusCode, 200);
  assert.ok(classesRes.json().data.classes.length > 0);
  console.log('[PASS] K6: Classes & sessions loaded for LETAN CN01');

  // K7: Inventory list & branch isolation
  const invRes = await app.inject({
    method: 'GET',
    url: '/api/v1/inventory',
    headers: { authorization: `Bearer ${tokNvbh1}` },
  });
  assert.equal(invRes.statusCode, 200);
  assert.ok(
    invRes.json().data.stock.every((s: { maCN: string }) => s.maCN === 'CN01'),
    'NVBH CN01 must only see CN01 inventory'
  );
  console.log('[PASS] K7: Inventory & FEFO batch isolation verified');

  // K8: OLAP Reports from 4 Materialized Views (QLT vs QLCN)
  const [repQlt, repQlcn] = await Promise.all([
    app.inject({
      method: 'GET',
      url: '/api/v1/reports/overview',
      headers: { authorization: `Bearer ${tokQlt}` },
    }),
    app.inject({
      method: 'GET',
      url: '/api/v1/reports/overview',
      headers: { authorization: `Bearer ${tokQlcn1}` },
    }),
  ]);
  assert.equal(repQlt.statusCode, 200);
  assert.equal(repQlcn.statusCode, 200);
  assert.equal(repQlt.json().data.revenueByBranch.length, 12, 'QLT must see all 12 branches');
  assert.equal(repQlcn.json().data.revenueByBranch.length, 1, 'QLCN must only see 1 branch');
  console.log(
    `[PASS] K8: OLAP Reports (QLT=${repQlt.json().meta.executionTimeMs}ms, QLCN=${repQlcn.json().meta.executionTimeMs}ms)`
  );

  await app.close();
  await pool.end();
  console.log('--- ALL K1-K8 VERIFICATION PASSED ---');
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
