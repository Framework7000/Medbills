import { seed, all } from './store.mjs';
import { Device, browser, sleep } from './device.mjs';
let bad = 0;
const ok = (what, yes, extra = '') => { if (!yes) bad++; console.log(yes ? '  ok  ' : 'FAIL  ', what, yes ? '' : extra); };
const stock = async (id) => (await all('batches')).filter((b) => b.medicineId === id).reduce((s, b) => s + b.quantity, 0);
const sales = async () => (await all('sales')).sort((a, b) => a.invoiceNumber.localeCompare(b.invoiceNumber));
let devices = [];
const step = async (name, fn) => { const t = Date.now(); try { await fn(); } catch (e) { ok(name, false, String(e).split('\n').slice(0, 2).join(' ').slice(0, 260)); for (const d of devices) await d.shot(`fail-${name.replace(/\W+/g, '-')}-${d.name}`); } console.log(`        (${name}: ${((Date.now() - t) / 1000).toFixed(1)} s)`); };
await seed();
const [pc, two] = await Promise.all([
  Device.open('counter', 'yash@test.local', { width: 1366, height: 800 }),
  Device.open('second', 'sita@test.local', { width: 1366, height: 800 }, { look: 'sea' }),
]);
devices = [pc, two];
for (const d of devices) await d.page.addStyleTag({ content: '.firebase-emulator-warning{display:none!important}' });
const add = async (d, name) => { await d.key('F2'); await d.type('Medicine, generic or barcode', name); await sleep(300); await d.key('Enter'); await sleep(450); if (await d.at('Add', 'button').count()) await d.tap('Add'); };
const next = async (d) => { await d.tap('Next bill'); await sleep(500); };

await step('two counters at the same moment', async () => {
  await Promise.all([add(pc, 'dolo'), add(two, 'dolo')]);
  await Promise.all([pc.tap('Complete sale'), two.tap('Complete sale')]);
  await Promise.all([pc.see(/Collect/), two.see(/Collect/)]);
  const s = await sales();
  ok('two sales, two numbers', s.length === 2 && new Set(s.map((x) => x.invoiceNumber)).size === 2, s.map((x) => x.invoiceNumber).join());
  ok('stock is right', (await stock('dolo')) === 300 - s.reduce((n, x) => n + x.lines.reduce((a, l) => a + l.quantity, 0), 0));
  await Promise.all([next(pc), next(two)]);
});

await step('internet off while completing', async () => {
  const n = (await sales()).length;
  await add(pc, 'pan');
  await pc.context.setOffline(true); await sleep(500);
  await pc.tap('Complete sale'); await sleep(4000);
 
  await pc.context.setOffline(false); await sleep(2500);
  if (!(await pc.at(/Collect/).count())) await pc.tap('Complete sale');
  await pc.see(/Collect/, 30000);
  await sleep(1500);
  ok('exactly one bill', (await sales()).length === n + 1, `${(await sales()).length - n}`);
  await next(pc);
});

console.log(pc.errors.slice(0, 6), two.errors.slice(0, 6));
await browser.close();
process.exit(bad ? 1 : 0);
