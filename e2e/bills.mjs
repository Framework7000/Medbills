import { seed, all } from './store.mjs';
import { Device, browser, sleep } from './device.mjs';
let bad = 0;
const ok = (what, yes, extra = '') => { if (!yes) bad++; console.log(yes ? '  ok  ' : 'FAIL  ', what, yes ? '' : extra); };
const stock = async (id) => (await all('batches')).filter((b) => b.medicineId === id).reduce((s, b) => s + b.quantity, 0);
const sales = async () => (await all('sales')).sort((a, b) => a.invoiceNumber.localeCompare(b.invoiceNumber));
const step = async (name, fn) => { const t = Date.now(); try { await fn(); } catch (e) { ok(name, false, String(e).split('\n').slice(0, 3).join(' ').slice(0, 300)); await pc.shot(`fail-${name.replace(/\W+/g, '-')}`); for (let i = 0; i < 3; i++) await pc.key('Escape'); } console.log(`        (${name}: ${((Date.now() - t) / 1000).toFixed(1)} s)`); };
await seed();
const pc = await Device.open('counter', 'yash@test.local', { width: 1366, height: 800 });
await pc.page.addStyleTag({ content: '.firebase-emulator-warning{display:none!important}' });
const add = async (name) => { await pc.key('F2'); await pc.type('Medicine, generic or barcode', name); await sleep(300); await pc.key('Enter'); await sleep(500); if (await pc.at('Add', 'button').count()) await pc.tap('Add'); await sleep(300); };
const fill = async (x, y, text) => { await pc.page.mouse.click(x, y); await sleep(250); await pc.page.keyboard.press('Control+A'); await pc.page.keyboard.type(text, { delay: 10 }); await sleep(200); };
const last = (name) => pc.page.getByRole('button', { name }).last();
const tapLast = async (name) => { const b = await last(name).boundingBox(); await pc.page.mouse.click(b.x + b.width / 2, b.y + b.height / 2); await sleep(400); };

await step('sell, give one strip back', async () => {
  await add('dolo'); await fill(1184, 160, 'Ramesh Patel'); await fill(1184, 212, '9876543210');
  await pc.tap('Complete sale'); await pc.see(/Collect/);
  ok('300 → 285', (await stock('dolo')) === 285, `${await stock('dolo')}`);
  await pc.tap(/^Return$/); await sleep(500); await pc.tap(/^All$/); await tapLast(/^Return$/); await sleep(2500);
  ok('back to 300', (await stock('dolo')) === 300, `${await stock('dolo')}`);
  const s = (await sales()).at(-1), r = await all('saleReturns');
  ok('the return is on record', r.length === 1 && r[0].saleId === s._id && s.refundedPaise === r[0].refundPaise, JSON.stringify([r[0]?.refundPaise, s.refundedPaise]));
  await pc.key('Escape'); await sleep(800);
});
await step('a known customer', async () => {
  await add('pan'); await fill(1184, 212, '9876543210'); await sleep(2500);
  await pc.tap('Complete sale'); await pc.see(/Collect/);
  ok('the name came by itself', (await sales()).at(-1).customerName === 'Ramesh Patel', (await sales()).at(-1).customerName);
});
await step('correct that bill', async () => {
  await pc.tap(/^Edit$/); await sleep(1200); await pc.tap('One pack more'); await sleep(400); await pc.tap('Save changes'); await sleep(3000);
  const s = (await sales()).filter((x) => x.invoiceNumber === 'INV/26-27/00002');
  ok('two strips now', (await stock('pan')) === 180, `${await stock('pan')}`);
  ok('same number, the old one marked replaced', s.length === 2 && s.filter((x) => x.isCancelled || x.status === 'cancelled' || x.replacedBy || x.replacedById).length === 1, JSON.stringify(s.map((x) => Object.fromEntries(Object.entries(x).filter(([k]) => /cancel|replac|status|edit/i.test(k))))));
 
});
await step('cancel it', async () => {
  await pc.tap('Cancel this sale'); await sleep(600); await pc.type(/Reason/, 'wrong medicine'); await pc.tap(/^Cancel sale$/); await sleep(2500);
  ok('stock is back', (await stock('pan')) === 200, `${await stock('pan')}`);
  await pc.key('Escape'); await sleep(800);
});
await step('medicine back without a bill', async () => {
  await pc.tap(/^Returns/); await sleep(800); await pc.tap(/^Return medicine$/); await sleep(800);
  await pc.page.keyboard.type('ascoril', { delay: 20 }); await sleep(900);
  await pc.tap(/Ascoril/); await sleep(800);
  await tapLast(/^Return$/); await sleep(2500);
  ok('one bottle more', (await stock('asc')) === 21, `${await stock('asc')}`);
  for (let i = 0; i < 2; i++) await pc.key('Escape');
});
console.log(pc.errors.slice(0, 6));
await browser.close(); process.exit(bad ? 1 : 0);
