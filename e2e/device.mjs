// One device: the real app in a browser, signed in, worked by its buttons.
import { createRequire } from 'node:module';
const { chromium } = createRequire('/')('playwright');
export const browser = await chromium.launch({ args: ['--disable-web-security', '--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export class Device {
  static async open(name, email, viewport, { look = 'forest' } = {}) {
    const d = new Device();
    d.name = name;
    d.context = await browser.newContext({ viewport, locale: 'en-IN', timezoneId: 'Asia/Kolkata' });
    d.page = await d.context.newPage();
    d.errors = [];
    d.page.on('console', (m) => m.type() === 'error' && d.errors.push(m.text().slice(0, 300)));
    d.page.on('pageerror', (e) => d.errors.push('page: ' + String(e).slice(0, 300)));
    await d.context.addInitScript((l) => localStorage.setItem('flutter.appearance.palette', JSON.stringify(l)), look);
    await d.page.goto('http://127.0.0.1:5055/');
    await d.page.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
    await d.page.evaluate(() => document.querySelector('flt-semantics-placeholder').click());
    await d.see('Sign in to your store');
    await d.type('Email', email);
    await d.type('Password', 'secret123');
    await d.tap('Sign in');
    return d;
  }
  at(text, role) { return role ? this.page.getByRole(role, { name: text }) : this.page.getByText(text).or(this.page.getByLabel(text)); }
  async see(text, ms = 15000) { await this.at(text).first().waitFor({ state: 'attached', timeout: ms }); }
  async gone(text, ms = 15000) { await this.at(text).first().waitFor({ state: 'detached', timeout: ms }); }
  async tap(name, { role = 'button', nth = 0 } = {}) {
    const l = this.page.getByRole(role, { name }).nth(nth);
    await l.waitFor({ state: 'attached', timeout: 15000 });
    const b = await l.boundingBox();
    await this.page.mouse.click(b.x + b.width / 2, b.y + b.height / 2);
    await sleep(350);
  }
  async type(label, text) {
    const f = this.page.getByRole('textbox', { name: label }).first();
    await f.waitFor({ state: 'attached', timeout: 15000 });
    const b = await f.boundingBox();
    await this.page.mouse.click(b.x + b.width / 2, b.y + b.height / 2);
    await sleep(200);
    await this.page.keyboard.press('Control+A');
    await this.page.keyboard.type(text, { delay: 12 });
    await sleep(250);
  }
  async key(k) { await this.page.keyboard.press(k); await sleep(300); }
  async shot(n) { await this.page.screenshot({ path: `${process.env.OUT ?? '.'}/${n}.png` }); }
  async words() { return this.page.evaluate(() => [...document.querySelectorAll('flt-semantics')].map((e) => [e.getAttribute('role'), (e.getAttribute('aria-label') ?? '') || (e.children.length ? '' : e.textContent)]).filter((x) => x[1]).map((x) => x.join(': ')).join('\n')); }
}
