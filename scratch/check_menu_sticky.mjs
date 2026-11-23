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

    // Emulate mobile viewport (e.g. iPhone / Android 390x844)
    await send('Emulation.setDeviceMetricsOverride', {
      width: 390,
      height: 844,
      deviceScaleFactor: 2,
      mobile: true,
    });

    // Directly open menu page
    await send('Page.navigate', { url: 'http://localhost:5173/menu?tableId=9&business_id=988' });
    await new Promise(r => setTimeout(r, 2000));

    // Inspect elements before scroll
    let infoBefore = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const header = document.querySelector('.app-header');
          const sticky = document.querySelector('.sticky-menu-controls');
          const searchInput = document.querySelector('.sticky-menu-controls input');
          const hRect = header ? header.getBoundingClientRect() : null;
          const sRect = sticky ? sticky.getBoundingClientRect() : null;
          const inputRect = searchInput ? searchInput.getBoundingClientRect() : null;
          const computedHeader = header ? window.getComputedStyle(header) : null;
          const computedSticky = sticky ? window.getComputedStyle(sticky) : null;
          return {
            headerRect: hRect,
            stickyRect: sRect,
            inputRect: inputRect,
            headerHeightStyle: computedHeader ? computedHeader.height : null,
            headerBg: computedHeader ? computedHeader.backgroundColor : null,
            stickyTopStyle: computedSticky ? computedSticky.top : null,
            stickyBg: computedSticky ? computedSticky.backgroundColor : null,
            headerVar: window.getComputedStyle(document.documentElement).getPropertyValue('--app-header-height')
          };
        })()
      `,
      returnByValue: true
    });
    console.log('Before scroll:', JSON.stringify(infoBefore.result?.value, null, 2));

    // Scroll down 250px
    await send('Runtime.evaluate', { expression: 'window.scrollTo(0, 250);' });
    await new Promise(r => setTimeout(r, 500));

    // Inspect elements after scroll
    let infoAfter = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const header = document.querySelector('.app-header');
          const sticky = document.querySelector('.sticky-menu-controls');
          const searchInput = document.querySelector('.sticky-menu-controls input');
          const hRect = header ? header.getBoundingClientRect() : null;
          const sRect = sticky ? sticky.getBoundingClientRect() : null;
          const inputRect = searchInput ? searchInput.getBoundingClientRect() : null;
          return {
            headerRect: hRect,
            stickyRect: sRect,
            inputRect: inputRect,
            gapBetweenHeaderAndSticky: sRect && hRect ? (sRect.top - hRect.bottom) : null,
            gapBetweenHeaderAndSearchInput: inputRect && hRect ? (inputRect.top - hRect.bottom) : null,
          };
        })()
      `,
      returnByValue: true
    });
    console.log('After scroll (250px):', JSON.stringify(infoAfter.result?.value, null, 2));

    // Screenshot after scroll
    const shot = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync('C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/sticky_menu_check_current.png', Buffer.from(shot.data, 'base64'));
    console.log('Saved sticky_menu_check_current.png');

    ws.close();
  });
}

run().catch(console.error);
