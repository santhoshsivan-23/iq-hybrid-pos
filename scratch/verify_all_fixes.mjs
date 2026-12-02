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
    console.log('Connected to Chrome CDP');

    // Emulate mobile viewport (e.g. 390x844 iPhone 12/13/14 or Android standard)
    await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });

    // Navigate to Menu page
    await send('Page.navigate', { url: 'http://localhost:5173/?tableId=1&business_id=988' });
    await new Promise(r => setTimeout(r, 1500));

    // Ensure session is set to Menu page
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          sessionStorage.setItem('smart_ordering_customer', JSON.stringify({ id: 1, name: 'Guest Tester', phone: '9876543210' }));
          window.location.hash = '';
          window.history.pushState({}, '', '/menu?tableId=1&business_id=988');
          window.dispatchEvent(new PopStateEvent('popstate'));
        })()
      `
    });
    await new Promise(r => setTimeout(r, 1200));

    // 1. Check Menu page initial state (Top of page)
    const initialCheck = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const bodyText = document.body.innerText;
          const hasGoodFood = bodyText.includes('Good Food');
          const hasGreatMood = bodyText.includes('Great Mood');
          const has40Off = bodyText.includes('40% OFF');
          const banner = document.querySelector('.banner-carousel-wrapper, .menu-headline-wrapper');
          const header = document.querySelector('.app-header');
          const controls = document.querySelector('.sticky-menu-controls');
          const hRect = header ? header.getBoundingClientRect() : null;
          const cRect = controls ? controls.getBoundingClientRect() : null;
          return {
            hasGoodFood,
            hasGreatMood,
            has40Off,
            hasBanner: !!banner,
            headerHeight: hRect ? hRect.height : 0,
            controlsTop: cRect ? cRect.top : 0,
            gapBeforeScroll: (cRect && hRect) ? (cRect.top - hRect.bottom) : null
          };
        })()
      `,
      returnByValue: true
    });
    console.log('1. Menu Initial Check:', initialCheck.result?.value);

    let shot1 = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/menu_top_fixed_clean.png', Buffer.from(shot1.data, 'base64'));
    console.log('Saved menu_top_fixed_clean.png');

    // 2. Scroll down 250px so search bar sticks flush with header
    await send('Runtime.evaluate', {
      expression: `window.scrollTo(0, 320);`
    });
    await new Promise(r => setTimeout(r, 600));

    const scrolledCheck = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const header = document.querySelector('.app-header');
          const controls = document.querySelector('.sticky-menu-controls');
          const hRect = header ? header.getBoundingClientRect() : null;
          const cRect = controls ? controls.getBoundingClientRect() : null;
          const cards = Array.from(document.querySelectorAll('.product-card')).map(card => {
            const r = card.getBoundingClientRect();
            const title = card.querySelector('.product-card-title, h3, .product-name')?.innerText;
            return { title, top: r.top, bottom: r.bottom };
          });
          return {
            headerBottom: hRect ? hRect.bottom : 0,
            controlsTop: cRect ? cRect.top : 0,
            gapWhenSticky: (cRect && hRect) ? (cRect.top - hRect.bottom) : null,
            firstCards: cards.slice(0, 3)
          };
        })()
      `,
      returnByValue: true
    });
    console.log('2. Menu Scrolled Check:', scrolledCheck.result?.value);

    let shot2 = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/menu_scrolled_sticky_flush.png', Buffer.from(shot2.data, 'base64'));
    console.log('Saved menu_scrolled_sticky_flush.png');

    // 3. Navigate to Current Order View with mock active order
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          window.history.pushState({}, '', '/order?tableId=1');
          window.dispatchEvent(new PopStateEvent('popstate'));
        })()
      `
    });
    await new Promise(r => setTimeout(r, 1200));

    const orderViewCheck = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const card = document.querySelector('.current-order-card');
          const scrollBox = document.querySelector('.order-items-scroll-box');
          const continueBtn = document.querySelector('.btn-continue-ordering');
          const items = Array.from(document.querySelectorAll('.order-item-row')).length;
          return {
            hasCard: !!card,
            hasScrollBox: !!scrollBox,
            itemsCount: items,
            continueBtnHeight: continueBtn ? continueBtn.offsetHeight : 0,
            continueBtnPadding: continueBtn ? window.getComputedStyle(continueBtn).padding : ''
          };
        })()
      `,
      returnByValue: true
    });
    console.log('3. Current Order View Check:', orderViewCheck.result?.value);

    let shot3 = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/current_order_compact_view.png', Buffer.from(shot3.data, 'base64'));
    console.log('Saved current_order_compact_view.png');

    ws.close();
    process.exit(0);
  });
}

run().catch(console.error);
