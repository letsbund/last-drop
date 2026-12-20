import { chromium } from 'playwright';

const browser = await chromium.launch({ headless: true });
const failures = [];
const pageErrors = [];

const mockSupabase = `
window.supabase = {
  createClient() {
    return {
      auth: {
        onAuthStateChange() {},
        async getSession() { return { data: { session: null }, error: null }; },
        async signInAnonymously({ options } = {}) {
          return {
            data: {
              user: {
                id: 'browser-smoke-guest',
                is_anonymous: true,
                user_metadata: options?.data || { display_name: 'SmokePlayer' }
              }
            },
            error: null
          };
        },
        async signOut() { return { error: null }; }
      },
      from() {
        return {
          select() {
            return {
              eq() {
                return {
                  async single() {
                    return {
                      data: {
                        display_name: 'SmokePlayer',
                        matches_played: 0,
                        wins: 0,
                        eliminations: 0,
                        current_win_streak: 0,
                        best_win_streak: 0
                      },
                      error: null
                    };
                  }
                };
              }
            };
          }
        };
      },
      async rpc() { return { data: [], error: null }; }
    };
  }
};
`;

async function newGamePage(label) {
  const page = await browser.newPage();
  page.on('pageerror', error => pageErrors.push(label + ': ' + error.message));
  page.on('console', message => {
    if (message.type() === 'error') failures.push(label + ' console: ' + message.text());
  });
  await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2', route =>
    route.fulfill({ status: 200, contentType: 'application/javascript', body: mockSupabase })
  );
  await page.route('https://unpkg.com/peerjs@1.5.5/dist/peerjs.min.js', route =>
    route.fulfill({ status: 200, contentType: 'application/javascript', body: 'window.Peer = class Peer { on(){} destroy(){} };' })
  );
  await page.goto('http://127.0.0.1:4173/', { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('#start', { timeout: 10000 });
  await page.waitForTimeout(250);
  return page;
}

try {
  const guestPage = await newGamePage('guest/battle');
  await guestPage.locator('#guestDisplayName').fill('SmokePlayer');
  const authBefore = await guestPage.locator('#authStatus').textContent();
  await guestPage.locator('#guestSignInButton').click();
  try {
    await guestPage.waitForFunction(() => getComputedStyle(document.getElementById('accountProfileView')).display !== 'none', null, { timeout: 5000 });
  } catch (error) {
    const diagnostic = await guestPage.evaluate(() => ({
      authStatus: document.getElementById('authStatus')?.textContent,
      guestButtonText: document.getElementById('guestSignInButton')?.textContent,
      guestButtonDisabled: document.getElementById('guestSignInButton')?.disabled,
      guestViewDisplay: getComputedStyle(document.getElementById('accountGuestView')).display,
      profileViewDisplay: getComputedStyle(document.getElementById('accountProfileView')).display,
      renderError: document.getElementById('renderError')?.textContent
    }));
    console.error('GUEST LOGIN DIAGNOSTIC', JSON.stringify({ authBefore, diagnostic, pageErrors, failures }));
    throw error;
  }
  await guestPage.locator('#start').click();
  await guestPage.waitForFunction(() => getComputedStyle(document.getElementById('overlay')).display === 'none', null, { timeout: 5000 });
  await guestPage.waitForTimeout(900);
  const battle = await guestPage.evaluate(() => ({
    mode: document.getElementById('modeLabel').textContent,
    renderError: getComputedStyle(document.getElementById('renderError')).display !== 'none',
    canvas: !!document.querySelector('#c')
  }));
  if (battle.mode !== 'SOLO • ISLAND 01' || battle.renderError || !battle.canvas) {
    failures.push('Battle Royale failed: ' + JSON.stringify(battle));
  }

  // Exercise the exact heavy path reported by players: sprinting while firing
  // repeatedly at live bots. This is a stability regression test, not a
  // machine-specific FPS benchmark.
  await guestPage.keyboard.down('w');
  await guestPage.keyboard.down('shift');
  await guestPage.locator('#c').dispatchEvent('mousedown', { button: 0 });
  await guestPage.waitForTimeout(1200);
  await guestPage.evaluate(() => document.dispatchEvent(new MouseEvent('mouseup', { button: 0, bubbles: true })));
  await guestPage.keyboard.up('w');
  await guestPage.keyboard.up('shift');
  const combatStress = await guestPage.evaluate(() => ({
    renderError: getComputedStyle(document.getElementById('renderError')).display !== 'none',
    fps: document.getElementById('fpsValue')?.textContent,
    ammo: document.getElementById('ammo')?.textContent,
    started: getComputedStyle(document.getElementById('overlay')).display === 'none'
  }));
  if (combatStress.renderError || !combatStress.started || !/^\\d+$/.test(combatStress.fps || '')) {
    failures.push('Movement/fire stress failed: ' + JSON.stringify(combatStress));
  }
  await guestPage.close();

  const trainingPage = await newGamePage('training');
  await trainingPage.locator('#trainingStart').click();
  await trainingPage.waitForFunction(() => getComputedStyle(document.getElementById('overlay')).display === 'none', null, { timeout: 5000 });
  await trainingPage.waitForTimeout(900);
  const training = await trainingPage.evaluate(() => ({
    mode: document.getElementById('modeLabel').textContent,
    renderError: getComputedStyle(document.getElementById('renderError')).display !== 'none',
    targets: (document.getElementById('left').textContent.match(/\d+/) || [])[0] || '0'
  }));
  if (training.mode !== 'WAFFEN-TRAINING • SCHIESSZIELE' || training.renderError || training.targets !== '4') {
    failures.push('Training failed: ' + JSON.stringify(training));
  }
  await trainingPage.close();

  if (pageErrors.length) failures.push(...pageErrors);
  if (failures.length) {
    console.error('LAST DROP browser smoke tests FAILED');
    for (const failure of failures) console.error(' - ' + failure);
    process.exitCode = 1;
  } else {
    console.log('LAST DROP browser smoke tests PASSED');
    console.log(' - Guest sign-in works');
    console.log(' - Battle Royale starts without renderer errors');
    console.log(' - Weapons training starts with 4 targets without renderer errors');
  }
} finally {
  await browser.close();
}
