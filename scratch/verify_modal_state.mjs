import http from 'http';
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
    await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });
    await send('Page.navigate', { url: 'http://localhost:5173/?tableId=12&business_id=988' });
    await new Promise(r => setTimeout(r, 1200));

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

    // Search Mixed Juice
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

    // Click Mixed Juice
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const cards = Array.from(document.querySelectorAll('.product-card'));
          const modCard = cards.find(c => c.textContent.includes('Mixed Juice'));
          if (modCard) {
            (modCard.querySelector('button') || modCard).click();
          }
        })()
      `
    });
    await new Promise(r => setTimeout(r, 800));

    // Get initial state
    const initial = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const rows = Array.from(document.querySelectorAll('.modifier-option-row')).map(r => r.innerText.replace(/\\n/g, ' '));
          const footer = document.querySelector('.modal-sheet-footer button')?.innerText;
          return { footer, rows };
        })()
      `,
      returnByValue: true
    });
    console.log('Initial modal state:', initial.result?.value);

    // Click "+" on Extra Sugar (first row, price +12)
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const plusBtns = document.querySelectorAll('.modal-sheet button[aria-label="Increase quantity"]');
          if (plusBtns[0]) plusBtns[0].click();
        })()
      `
    });
    await new Promise(r => setTimeout(r, 400));

    // Get updated state after "+"
    const afterPlus = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const rows = Array.from(document.querySelectorAll('.modifier-option-row')).map(r => r.innerText.replace(/\\n/g, ' '));
          const footer = document.querySelector('.modal-sheet-footer button')?.innerText;
          return { footer, rows };
        })()
      `,
      returnByValue: true
    });
    console.log('After + on Extra Sugar:', afterPlus.result?.value);

    // Click "-" on Extra Ice (second row, price -14, quantity becomes 0)
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const minusBtns = document.querySelectorAll('.modal-sheet button[aria-label="Decrease quantity"]');
          if (minusBtns[1]) minusBtns[1].click();
        })()
      `
    });
    await new Promise(r => setTimeout(r, 400));

    // Get updated state after "-"
    const afterMinus = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const rows = Array.from(document.querySelectorAll('.modifier-option-row')).map(r => r.innerText.replace(/\\n/g, ' '));
          const footer = document.querySelector('.modal-sheet-footer button')?.innerText;
          return { footer, rows };
        })()
      `,
      returnByValue: true
    });
    console.log('After - on Extra Ice:', afterMinus.result?.value);

    ws.close();
    process.exit(0);
  });
}

run().catch(console.error);
