// A made-up shop on the local emulators, behind a line as slow as a real one:
// port 8081 is Firestore, DELAY ms further away in each direction. Port 8082
// takes what save.dart has to say, and pulls the plug (/off, /on).
import http from 'node:http';
import net from 'node:net';
import { put, seed } from '../e2e/store.mjs';

await seed();
const now = new Date();
for (let i = 1; i <= 12; i++) {
  const id = `m${i}`;
  await put(`stores/store_primary/medicines/${id}`, { id, storeId: 'store_primary', catalogueId: null, name: `Medicine ${i}`, genericName: 'Something', manufacturer: 'Test Labs', type: 'Tablet', packSizeLabel: 'Strip of 10', unitsPerPack: 10, hsnCode: '30049099', gstRate: 5, scheduleType: 'OTC', barcode: null, minStock: 20, shelfLocation: '', updatedAt: now });
  await put(`stores/store_primary/batches/${id}__B1`, { id: `${id}__B1`, storeId: 'store_primary', medicineId: id, batchNumber: 'B1', expiryDate: new Date(now.getFullYear() + 2, 11, 31), purchasePricePaise: 7000, mrpPaise: 10000, quantity: 1000, isBlocked: false, createdAt: now });
}

const delay = Number(process.env.DELAY ?? 30);
let on = true;
const open = new Set();
net.createServer((app) => {
  if (!on) return app.destroy();
  const store = net.connect(8080, '127.0.0.1');
  for (const [from, to] of [[app, store], [store, app]]) {
    open.add(from);
    from.setNoDelay(true);
    from.on('data', (d) => setTimeout(() => to.writable && to.write(d), delay));
    from.on('end', () => setTimeout(() => to.end(), delay));
    from.on('error', () => to.destroy());
    // What is still on its way comes first.
    from.on('close', () => { open.delete(from); setTimeout(() => to.destroy(), delay + 20); });
  }
}).listen(8081, '127.0.0.1');

http.createServer((q, a) => {
  const at = new URL(q.url, 'http://x');
  if (at.pathname === '/say') console.log(at.searchParams.get('line'));
  if (at.pathname === '/on') on = true;
  if (at.pathname === '/off') { on = false; for (const s of open) s.destroy(); }
  a.writeHead(200, { 'Access-Control-Allow-Origin': '*' }).end('ok');
}).listen(8082, '127.0.0.1', () => console.log(`the shop is open, ${2 * delay} ms there and back`));
