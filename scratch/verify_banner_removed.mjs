import http from 'http';
import fs from 'fs';
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const WebSocket = require('D:/Z-React/POS-Flutter/Food Delivery POS/IQ-Restaurant-POS/pos_backend/node_modules/ws');

function getWsUrl() {
  return new Promise((resolve, reject) => {
    http.get('http://127.0.0.1:9222/json/list', (res) => {
      let data = '';
      res.on('data', chunk => data += chunk);
      res.on('end', () => {
        try {
          const list = JSON.parse(data);
          resolve(list[0].webSocketDebuggerUrl);
        } catch (e) { reject(e); }
      });
    }).on('error', reject);
  });
}

async function run() {
  const wsUrl = await getWsUrl();
  const ws = new WebSocket(wsUrl);
  let id = 1;
  const send = (method, params = {}) => new Promise((resolve) => {
    const msgId = id++;
    const handler = (data) => {
      const msg = JSON.parse(data);
      if (msg.id === msgId) {
        ws.off('message', handler);
        resolve(msg.result);
      }
    };
    ws.on('message', handler);
    ws.send(JSON.stringify({ id: msgId, method, params }));
  });

  ws.on('open', async () => {
    console.log('Connected to CDP');

    await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });

    // Navigate to Menu page
    await send('Page.navigate', { url: 'http://localhost:5173/?tableId=12&business_id=988' });
    await new Promise(r => setTimeout(r, 1000));

    // Ensure customer session & navigate to menu
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          localStorage.setItem('smart_ordering_customer', JSON.stringify({ id: 3, name: 'PC', phone: '9025427271' }));
          window.location.reload();
        })()
      `
    });
    await new Promise(r => setTimeout(r, 2000));

    // Click Start Order
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const btn = document.querySelector('.landing-start-order-btn') || Array.from(document.querySelectorAll('button')).find(b => b.textContent.includes('Start Order'));
          if (btn) btn.click();
        })()
      `
    });
    await new Promise(r => setTimeout(r, 2000));

    // Check menu page content on initial load
    const check1 = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const bodyText = document.body.innerText;
          const hasGoodFood = bodyText.includes('Good Food');
          const hasGreatMood = bodyText.includes('Great Mood');
          const has40Off = bodyText.includes('40% OFF');
          const hasBurger = bodyText.includes('🍔');
          const hero = document.querySelector('.collapsible-hero-section');
          return {
            hasGoodFood,
            hasGreatMood,
            has40Off,
            hasBurger,
            heroHtml: hero ? hero.innerHTML.slice(0, 300) : 'none'
          };
        })()
      `,
      returnByValue: true
    });
    console.log('Initial Menu Page Check:', check1.result?.value);

    // Now reload/refresh the page while on /menu
    console.log('Reloading menu page to test refresh behavior...');
    await send('Page.reload');
    await new Promise(r => setTimeout(r, 800));

    // Check content right after reload
    const checkAfterReload = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const bodyText = document.body.innerText;
          const hasGoodFood = bodyText.includes('Good Food');
          const hasGreatMood = bodyText.includes('Great Mood');
          const has40Off = bodyText.includes('40% OFF');
          const hasBurger = bodyText.includes('🍔');
          const hero = document.querySelector('.collapsible-hero-section');
          return {
            hasGoodFood,
            hasGreatMood,
            has40Off,
            hasBurger,
            heroHtml: hero ? hero.innerHTML.slice(0, 300) : 'none'
          };
        })()
      `,
      returnByValue: true
    });
    console.log('After Reload Check (immediate):', checkAfterReload.result?.value);

    await new Promise(r => setTimeout(r, 1500));
    const checkAfterFullLoad = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const bodyText = document.body.innerText;
          const hasGoodFood = bodyText.includes('Good Food');
          const hasGreatMood = bodyText.includes('Great Mood');
          const has40Off = bodyText.includes('40% OFF');
          const hasBurger = bodyText.includes('🍔');
          const hero = document.querySelector('.collapsible-hero-section');
          return {
            hasGoodFood,
            hasGreatMood,
            has40Off,
            hasBurger,
            heroHtml: hero ? hero.innerHTML.slice(0, 300) : 'none'
          };
        })()
      `,
      returnByValue: true
    });
    console.log('After Full Load Check:', checkAfterFullLoad.result?.value);

    const shot = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/menu_refreshed_no_static_banner.png', Buffer.from(shot.data, 'base64'));
    console.log('Saved menu_refreshed_no_static_banner.png');

    ws.close();
    process.exit(0);
  });
}

run().catch(console.error);
