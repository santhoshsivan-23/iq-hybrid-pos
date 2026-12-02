import { spawn } from 'child_process';
import fs from 'fs';

const chromePath = 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe';
const userDataDir = 'C:\\Users\\warely\\AppData\\Local\\Temp\\chrome_debug_cart_redesign';
const artifactDir = 'C:\\Users\\warely\\.gemini\\antigravity\\brain\\07e04198-333b-4ce6-be3c-9a5ebe3670a4';

async function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

async function run() {
  console.log('Launching headless Chrome for Smart Ordering Cart Verification...');
  const chrome = spawn(chromePath, [
    '--headless=new',
    '--remote-debugging-port=9228',
    `--user-data-dir=${userDataDir}`,
    '--no-first-run',
    '--no-default-browser-check',
  ]);

  chrome.on('error', (err) => console.error('Chrome spawn error:', err));

  let targets = null;
  for (let i = 0; i < 20; i++) {
    await sleep(500);
    try {
      const res = await fetch('http://127.0.0.1:9228/json');
      targets = await res.json();
      if (targets && targets.length > 0) break;
    } catch (e) {}
  }

  if (!targets || targets.length === 0) {
    console.error('Failed to get CDP targets on 9228');
    chrome.kill();
    return;
  }

  const wsUrl = targets[0].webSocketDebuggerUrl;
  const ws = new WebSocket(wsUrl);

  let id = 1;
  const pending = new Map();

  ws.onmessage = (event) => {
    const msg = JSON.parse(event.data);
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) reject(msg.error);
      else resolve(msg.result);
    }
  };

  await new Promise((r) => (ws.onopen = r));

  function send(method, params = {}) {
    return new Promise((resolve, reject) => {
      const curId = id++;
      pending.set(curId, { resolve, reject });
      ws.send(JSON.stringify({ id: curId, method, params }));
    });
  }

  try {
    await send('Page.enable');
    await send('Runtime.enable');

    // Mobile viewport matching user's phone / device
    await send('Emulation.setDeviceMetricsOverride', {
      width: 390,
      height: 844,
      deviceScaleFactor: 2,
      mobile: true,
    });

    console.log('Navigating to http://localhost:5173/cart?takeaway=1&businessId=988 ...');
    await send('Page.navigate', { url: 'http://localhost:5173/cart?takeaway=1&businessId=988' });
    await sleep(1500);

    // Seed cart in localStorage
    await send('Runtime.evaluate', {
      expression: `
        (() => {
          const sampleCart = [
            {
              cartKey: 'bubble_tea_exact',
              product_id: 101,
              product_name: 'Bubble Tea',
              price: 12.00,
              unitPrice: 12.00,
              quantity: 12,
              total: 144.00,
              product_type: 'single'
            }
          ];
          localStorage.setItem('smart_ordering_business_id', '988');
          localStorage.setItem('smart_ordering_cart', JSON.stringify(sampleCart));
        })()
      `
    });

    // Reload page to reflect seeded cart
    await send('Page.navigate', { url: 'http://localhost:5173/cart?takeaway=1&businessId=988' });
    await sleep(2000);

    const bodyText = await send('Runtime.evaluate', {
      expression: 'document.body.innerText',
      returnByValue: true
    });
    console.log('Body text:', bodyText.result?.value);
    const layoutEval = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const divs = Array.from(document.querySelectorAll('div'));
          const card = divs.find(d => d.textContent.includes('Bubble Tea') && d.textContent.includes('144.00') && d.textContent.includes('each'));
          if (!card) return { found: false };

          const rect = card.getBoundingClientRect();
          const hasItemPriceLabel = card.textContent.includes('Item Price');
          const hasQuantityLabel = card.textContent.includes('Quantity');
          const textContent = card.innerText;

          return {
            found: true,
            hasItemPriceLabel,
            hasQuantityLabel,
            cardWidth: rect.width,
            cardHeight: rect.height,
            textContent
          };
        })()
      `,
      returnByValue: true
    });

    console.log('Cart card verification result:', layoutEval.result?.value);

    // Take screenshot of the card
    const cardRectEval = await send('Runtime.evaluate', {
      expression: `
        (() => {
          const divs = Array.from(document.querySelectorAll('div'));
          // Get the innermost container containing Bubble Tea and ₹144.00
          const matching = divs.filter(d => d.textContent.includes('Bubble Tea') && d.textContent.includes('144.00') && d.textContent.includes('each'));
          // Smallest height is the innermost card
          matching.sort((a, b) => a.getBoundingClientRect().height - b.getBoundingClientRect().height);
          const card = matching[0];
          if (card) {
            const r = card.getBoundingClientRect();
            return { x: r.x, y: r.y, width: r.width, height: r.height };
          }
          return null;
        })()
      `,
      returnByValue: true
    });

    const cardRect = cardRectEval.result?.value;
    console.log('Innermost Card bounding rect:', cardRect);

    if (cardRect) {
      const cardClipScreenshot = await send('Page.captureScreenshot', {
        format: 'png',
        clip: {
          x: Math.max(0, cardRect.x - 4),
          y: Math.max(0, cardRect.y - 4),
          width: cardRect.width + 8,
          height: cardRect.height + 8,
          scale: 2
        }
      });
      const cardPath = `${artifactDir}/smart_ordering_cart_item_exact_closeup.png`;
      fs.writeFileSync(cardPath, Buffer.from(cardClipScreenshot.data, 'base64'));
      console.log(`Saved screenshot: ${cardPath} (${cardClipScreenshot.data.length} bytes)`);
    }

    const fullPageScreenshot = await send('Page.captureScreenshot', {
      format: 'png'
    });
    const fullPath = `${artifactDir}/smart_ordering_cart_exact_redesign.png`;
    fs.writeFileSync(fullPath, Buffer.from(fullPageScreenshot.data, 'base64'));
    console.log(`Saved screenshot: ${fullPath} (${fullPageScreenshot.data.length} bytes)`);

  } catch (err) {
    console.error('Error during test execution:', err);
  } finally {
    ws.close();
    chrome.kill();
    console.log('Finished and cleaned up Chrome process.');
  }
}

run();
