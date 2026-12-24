// The local emulators' store, read and filled past the rules (never a live one:
// a project named "demo-…" can't reach Firebase).
export const FS = 'http://127.0.0.1:8080/v1/projects/demo-medbills/databases/(default)/documents';
const AU = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const H = { Authorization: 'Bearer owner', 'Content-Type': 'application/json' };
export const enc = (v) =>
  v === null || v === undefined ? { nullValue: null }
  : typeof v === 'boolean' ? { booleanValue: v }
  : typeof v === 'number' ? (Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v })
  : v instanceof Date ? { timestampValue: v.toISOString() }
  : Array.isArray(v) ? { arrayValue: { values: v.map(enc) } }
  : typeof v === 'object' ? { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)])) } }
  : { stringValue: v };
export const dec = (f) => {
  const [k, v] = Object.entries(f)[0];
  return k === 'integerValue' ? Number(v) : k === 'mapValue' ? doc(v.fields) : k === 'arrayValue' ? (v.values ?? []).map(dec) : k === 'nullValue' ? null : k === 'timestampValue' ? new Date(v) : v;
};
const doc = (fields) => Object.fromEntries(Object.entries(fields ?? {}).map(([k, v]) => [k, dec(v)]));
export async function put(path, data) {
  const r = await fetch(`${FS}/${path}`, { method: 'PATCH', headers: H, body: JSON.stringify({ fields: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, enc(v)])) }) });
  if (!r.ok) throw new Error(await r.text());
}
export async function all(coll) {
  const out = [];
  let token = '';
  do {
    const r = await (await fetch(`${FS}/stores/store_primary/${coll}?pageSize=300${token && `&pageToken=${token}`}`, { headers: H })).json();
    out.push(...(r.documents ?? []).map((d) => ({ _id: d.name.split('/').pop(), ...doc(d.fields) })));
    token = r.nextPageToken ?? '';
  } while (token);
  return out;
}
export async function user(email, password) {
  const r = await (await fetch(`${AU}/accounts:signUp?key=fake`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email, password, returnSecureToken: true }) })).json();
  return r.localId;
}
export async function wipe() {
  await fetch('http://127.0.0.1:8080/emulator/v1/projects/demo-medbills/databases/(default)/documents', { method: 'DELETE' });
  await fetch('http://127.0.0.1:9099/emulator/v1/projects/demo-medbills/accounts', { method: 'DELETE', headers: H });
}
export async function seed() {
  await wipe();
  const now = new Date();
  for (const [email, role, name] of [['yash@test.local', 'owner', 'Yash'], ['ravi@test.local', 'pharmacist', 'Ravi'], ['sita@test.local', 'counterStaff', 'Sita']]) {
    const uid = await user(email, 'secret123');
    await put(`users/${uid}`, { uid, storeId: 'store_primary', role, active: true, name, email });
  }
  await put('stores/store_primary', { storeId: 'store_primary', name: 'Test Medical', addressLine: 'Napier Town', city: 'Jabalpur', state: 'Madhya Pradesh', phone: '', gstin: '', drugLicenseNumbers: '' });
  const meds = [
    ['dolo', 'Dolo 650', 'Paracetamol 650mg', 15, 'OTC', 'Strip of 15', 3360], ['pan', 'Pantocid 40', 'Pantoprazole 40mg', 10, 'H', 'Strip of 10', 12000],
    ['alp', 'Restyl 0.5', 'Alprazolam 0.5mg', 10, 'H1', 'Strip of 10', 4500], ['asc', 'Ascoril LS Syrup', 'Ambroxol', 1, 'OTC', 'Bottle of 100 ml', 11800],
  ];
  for (const [id, name, genericName, units, scheduleType, packSizeLabel, mrp] of meds) {
    await put(`stores/store_primary/medicines/${id}`, { id, storeId: 'store_primary', catalogueId: null, name, genericName, manufacturer: 'Test Labs', type: 'Tablet', packSizeLabel, unitsPerPack: units, hsnCode: '30049099', gstRate: 5, scheduleType, barcode: null, minStock: units * 2, shelfLocation: 'A1', updatedAt: now });
    await put(`stores/store_primary/batches/${id}__B1`, { id: `${id}__B1`, storeId: 'store_primary', medicineId: id, batchNumber: 'B1', expiryDate: new Date(now.getFullYear() + 2, 11, 31), purchasePricePaise: Math.round(mrp * 0.7), mrpPaise: mrp, quantity: units * 20, isBlocked: false, createdAt: now });
  }
}
