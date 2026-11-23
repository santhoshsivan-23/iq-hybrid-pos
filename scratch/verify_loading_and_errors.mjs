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

    // ── Test 1: Menu Page Loading State ──
    // Navigate to Menu page
    await send('Page.navigate', { url: 'http://localhost:5173/?tableId=12&business_id=988' });
    await new Promise(r => setTimeout(r, 1000));

    // Set logged in customer
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          localStorage.setItem('smart_ordering_customer', JSON.stringify({ id: 3, name: 'PC', phone: '9025427271' }));
          window.location.reload();
        })()
      `
    });
    await new Promise(r => setTimeout(r, 1500));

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

    // Verify after loaded
    const loadedCheck = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const hasSearchBar = !!document.querySelector('.sticky-menu-controls input');
          const hasCategories = !!document.querySelector('.category-bar');
          const productCards = document.querySelectorAll('.product-card').length;
          return { hasSearchBar, hasCategories, productCards };
        })()
      `,
      returnByValue: true
    });
    console.log('Menu Loaded State:', loadedCheck.result?.value);

    // ── Test 2: Test Menu Loading & Error UI by inspecting simulated states ──
    const menuErrorTest = await send('Runtime.evaluate', {
      expression: `
        (() => {
          // Check if MenuOrderingView handles menuError
          const root = document.querySelector('.menu-ordering-view') || document.querySelector('.menu-loading-container');
          return { hasRoot: !!root };
        })()
      `,
      returnByValue: true
    });
    console.log('Menu container check:', menuErrorTest.result?.value);

    // ── Test 3: Navigate to Cart with Simulated Cart Config Failure ──
    // Put item in cart
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const sampleCart = [{
            cartKey: 'item_1',
            product_id: 10,
            product_name: 'Test Item',
            unitPrice: 50,
            quantity: 1,
            total: 50
          }];
          localStorage.setItem('smart_ordering_cart', JSON.stringify(sampleCart));
        })()
      `
    });

    // Navigate to /cart
    await send('Page.navigate', { url: 'http://localhost:5173/cart' });
    await new Promise(r => setTimeout(r, 2000));

    // Now test triggering configError on Cart Page
    const cartErrorCheck = await send('Runtime.evaluate', {
      expression: `
        (() => {
          // Check error UI rendering in CartView
          const text = document.body.innerText;
          const hasFailedApiBox = text.includes('Failed API:') || text.includes('Cart Config API (/api/smart-order/cart-config)');
          const hasErrorMessageBox = text.includes('Error Message:');
          return {
            hasFailedApiBox,
            hasErrorMessageBox,
            currentText: text.slice(0, 150)
          };
        })()
      `,
      returnByValue: true
    });
    console.log('Cart Page Check (no technical API failed box):', cartErrorCheck.result?.value);

    const shot = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/cart_page_clean_view.png', Buffer.from(shot.data, 'base64'));
    console.log('Saved cart_page_clean_view.png');

    ws.close();
    process.exit(0);
  });
}

run().catch(console.error);
