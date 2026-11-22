import http from 'http';
import fs from 'fs';
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const WebSocket = require('D:/Z-React/POS-Flutter/Food Delivery POS/IQ-Restaurant-POS/pos_backend/node_modules/ws');

function getWsUrl() {
  return new Promise((resolve, reject) => {
    http.get('http://127.0.0.1:9222/json/new', (res) => {
      let data = '';
      res.on('data', chunk => data += chunk);
      res.on('end', () => {
        try {
          const target = JSON.parse(data);
          if (target && target.webSocketDebuggerUrl) resolve(target.webSocketDebuggerUrl);
          else reject(new Error('No target created: ' + data));
        } catch (e) { reject(e); }
      });
    }).on('error', reject);
  });
}

async function main() {
  try {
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
      await send('Emulation.setDeviceMetricsOverride', {
        width: 390,
        height: 844,
        deviceScaleFactor: 2,
        mobile: true,
      });

      await send('Page.navigate', { url: 'http://localhost:5173/#/cart' });
      await new Promise(r => setTimeout(r, 1200));

      await send('Runtime.evaluate', {
        expression: `
          (() => {
            const sampleCart = [
              {
                cartKey: 'bubble_tea_1',
                product_id: 101,
                product_name: 'Bubble Tea',
                price: 12.00,
                unitPrice: 12.00,
                quantity: 12,
                total: 144.00,
                product_type: 'single'
              }
            ];
            // Look for cart setter or put in localStorage
            localStorage.setItem('iq_pos_smart_cart', JSON.stringify(sampleCart));
            localStorage.setItem('smart_ordering_cart', JSON.stringify(sampleCart));
          })()
        `
      });

      // Reload
      await send('Page.navigate', { url: 'http://localhost:5173/#/cart' });
      await new Promise(r => setTimeout(r, 1500));

      // Let's find the card element bounding box
      const rectRes = await send('Runtime.evaluate', {
        expression: `
          (() => {
            const divs = Array.from(document.querySelectorAll('div'));
            const card = divs.find(d => d.textContent.includes('Bubble Tea') && d.textContent.includes('₹144.00') && d.children.length >= 3);
            if (card) {
              const r = card.getBoundingClientRect();
              return { x: r.x, y: r.y, width: r.width, height: r.height };
            }
            return null;
          })()
        `,
        returnByValue: true
      });

      console.log('Rect found:', rectRes.result?.value);
      const rect = rectRes.result?.value;

      const screenshot = await send('Page.captureScreenshot', {
        format: 'png',
        clip: rect ? {
          x: Math.max(0, rect.x - 10),
          y: Math.max(0, rect.y - 10),
          width: rect.width + 20,
          height: rect.height + 20,
          scale: 2
        } : undefined
      });

      fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/current_rendered_cart_item.png', Buffer.from(screenshot.data, 'base64'));
      console.log('Saved current_rendered_cart_item.png');

      const fullPage = await send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/current_rendered_cart_page.png', Buffer.from(fullPage.data, 'base64'));
      console.log('Saved current_rendered_cart_page.png');

      ws.close();
      process.exit(0);
    });
  } catch (err) {
    console.error(err);
    process.exit(1);
  }
}

main();
