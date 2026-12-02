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
          if (list && list.length > 0 && list[0].webSocketDebuggerUrl) {
            resolve(list[0].webSocketDebuggerUrl);
          } else {
            // fallback to PUT /json/new
            const req = http.request({
              hostname: '127.0.0.1',
              port: 9222,
              path: '/json/new',
              method: 'PUT'
            }, (res2) => {
              let data2 = '';
              res2.on('data', chunk => data2 += chunk);
              res2.on('end', () => {
                const target = JSON.parse(data2);
                resolve(target.webSocketDebuggerUrl);
              });
            });
            req.on('error', reject);
            req.end();
          }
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

    // 1. Mobile viewport
    await send('Emulation.setDeviceMetricsOverride', {
      width: 390,
      height: 844,
      deviceScaleFactor: 2,
      mobile: true,
    });

    // 2. Navigate and set customer session
    await send('Page.navigate', { url: 'http://localhost:5173/?tableId=12&business_id=988' });
    await new Promise(r => setTimeout(r, 1200));

    await send('Runtime.evaluate', {
      expression: `
        (() => {
          localStorage.setItem('smart_ordering_customer', JSON.stringify({
            id: 3,
            name: 'PC International Pte Ltd',
            phone: '9025427271'
          }));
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
    await new Promise(r => setTimeout(r, 2500));

    const pageInfo = await send('Runtime.evaluate', {
      expression: '({ href: window.location.href, title: document.title, text: document.body.innerText.slice(0, 300) })',
      returnByValue: true
    });
    console.log('Page state:', pageInfo.result?.value);

    // 3. Scroll down so sticky controls dock
    await send('Runtime.evaluate', {
      expression: 'window.scrollTo(0, 400);'
    });
    await new Promise(r => setTimeout(r, 800));

    // Take screenshot of scrolled menu page
    const shot1 = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/sticky_search_gap_fixed.png', Buffer.from(shot1.data, 'base64'));
    console.log('Saved sticky_search_gap_fixed.png');

    // Check gap coordinates via DOM
    const checkGap = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const header = document.querySelector('.app-header');
          const sticky = document.querySelector('.sticky-menu-controls');
          if (!header || !sticky) return { error: 'elements not found' };
          const hRect = header.getBoundingClientRect();
          const sRect = sticky.getBoundingClientRect();
          return {
            headerBottom: hRect.bottom,
            stickyTop: sRect.top,
            gap: sRect.top - hRect.bottom
          };
        })()
      `,
      returnByValue: true
    });
    console.log('Sticky gap analysis:', checkGap.result?.value);

    // 4. Search for "Mixed Juice" and click it
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const input = document.querySelector('input');
          if (input) {
            input.focus();
            const nativeSetter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
            nativeSetter.call(input, 'Mixed Juice');
            input.dispatchEvent(new Event('input', { bubbles: true }));
          }
        })()
      `
    });
    await new Promise(r => setTimeout(r, 1200));

    const clickMod = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const cards = Array.from(document.querySelectorAll('.product-card'));
          const modCard = cards.find(c => c.textContent.includes('Mixed Juice'));
          if (modCard) {
            const btn = modCard.querySelector('button') || modCard;
            btn.click();
            return { clicked: true, text: modCard.textContent.slice(0, 60) };
          }
          return { clicked: false, availableCards: cards.map(c => c.textContent.slice(0, 30)) };
        })()
      `,
      returnByValue: true
    });
    console.log('Click modifier product result:', clickMod.result?.value);
    await new Promise(r => setTimeout(r, 800));

    // Inspect modal DOM: verify no checkboxes and stepper exists
    const modalCheck = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const sheet = document.querySelector('.modal-sheet');
          if (!sheet) return { error: 'modal-sheet not found' };
          const checkboxes = sheet.querySelectorAll('input[type="checkbox"]');
          const minusBtns = sheet.querySelectorAll('button[aria-label="Decrease quantity"]');
          const plusBtns = sheet.querySelectorAll('button[aria-label="Increase quantity"]');
          const rows = Array.from(sheet.querySelectorAll('.modifier-option-row')).map(r => r.innerText.replace(/\\n/g, ' '));
          const footerBtn = sheet.querySelector('.modal-sheet-footer button')?.innerText;
          return {
            hasModal: true,
            checkboxCount: checkboxes.length,
            minusBtnCount: minusBtns.length,
            plusBtnCount: plusBtns.length,
            rows,
            footerBtn
          };
        })()
      `,
      returnByValue: true
    });
    console.log('Modal check result:', modalCheck.result?.value);

    // Screenshot of Modifier modal
    const shot2 = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/modifier_modal_stepper.png', Buffer.from(shot2.data, 'base64'));
    console.log('Saved modifier_modal_stepper.png');

    // 5. Test clicking "+" button on first modifier
    const testPlus = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const plusBtns = Array.from(document.querySelectorAll('.modal-sheet button[aria-label="Increase quantity"]'));
          if (plusBtns.length > 0) {
            plusBtns[0].click();
            const footer = document.querySelector('.modal-sheet-footer button');
            return { clickedPlus: true, footerText: footer ? footer.textContent : '' };
          }
          return { clickedPlus: false };
        })()
      `,
      returnByValue: true
    });
    console.log('Test Plus button:', testPlus.result?.value);
    await new Promise(r => setTimeout(r, 500));

    const shot3 = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/modifier_modal_stepper_increased.png', Buffer.from(shot3.data, 'base64'));
    console.log('Saved modifier_modal_stepper_increased.png');

    ws.close();
    process.exit(0);
  });
}

run().catch(console.error);
