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

    // Ensure session with customer and token
    await send('Page.navigate', { url: 'http://localhost:5173/?tableId=12&business_id=988' });
    await new Promise(r => setTimeout(r, 1000));

    // Get a valid customer token from login or db
    const authRes = await send('Runtime.evaluate', {
      expression: `
        (async () => {
          try {
            const res = await fetch('http://localhost:5000/api/customer/auth/login', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ phone: '9025427271', business_id: '988' })
            });
            const data = await res.json();
            if (data.token) {
              localStorage.setItem('smart_ordering_token', data.token);
              localStorage.setItem('smart_ordering_customer', JSON.stringify(data.customer));
              return { success: true, token: data.token.slice(0, 10) };
            }
            return { success: false, data };
          } catch (e) {
            return { error: e.message };
          }
        })()
      `,
      awaitPromise: true,
      returnByValue: true
    });
    console.log('Auth login result:', authRes.result?.value);

    // Navigate to /orders
    await send('Page.navigate', { url: 'http://localhost:5173/orders' });
    await new Promise(r => setTimeout(r, 2500));

    // Check order cards
    const checkOrders = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const cards = Array.from(document.querySelectorAll('.order-history-card'));
          return cards.map(c => {
            const num = c.querySelector('.order-num-tag')?.innerText;
            const status = c.querySelector('.order-pill-status')?.innerText;
            const payMethodEl = c.querySelector('.order-pay-method');
            const payMethod = payMethodEl ? payMethodEl.innerText : null;
            const payStatus = c.querySelector('.order-pay-status-pill')?.innerText;
            return { num, status, payMethod, payStatus };
          });
        })()
      `,
      returnByValue: true
    });
    console.log('Orders check in Order History:', checkOrders.result?.value);

    const shot = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/order_history_kitchen_in_check.png', Buffer.from(shot.data, 'base64'));
    console.log('Saved order_history_kitchen_in_check.png');

    ws.close();
    process.exit(0);
  });
}

run().catch(console.error);
