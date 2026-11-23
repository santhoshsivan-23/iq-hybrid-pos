import puppeteer from 'puppeteer';

(async () => {
  const browser = await puppeteer.launch({
    headless: 'new',
    args: ['--no-sandbox', '--disable-setuid-sandbox']
  });

  const page = await browser.newPage();
  await page.setViewport({ width: 390, height: 844, deviceScaleFactor: 2 });

  await page.goto('http://localhost:5173/?tableId=1', { waitUntil: 'networkidle2' });

  // Wait for products to load
  await page.waitForSelector('.product-card, .menu-ordering-wrapper', { timeout: 10000 });
  await new Promise(r => setTimeout(r, 1000));

  // Inspect layout before scroll
  const infoBefore = await page.evaluate(() => {
    const header = document.querySelector('.app-header');
    const controls = document.querySelector('.sticky-menu-controls');
    const hero = document.querySelector('.collapsible-hero-section');
    const headerRect = header ? header.getBoundingClientRect() : null;
    const controlsRect = controls ? controls.getBoundingClientRect() : null;
    const heroRect = hero ? hero.getBoundingClientRect() : null;
    const cssHeaderHeight = getComputedStyle(document.documentElement).getPropertyValue('--app-header-height');
    return {
      headerRect,
      controlsRect,
      heroRect,
      cssHeaderHeight,
      headerHeight: header ? header.offsetHeight : null
    };
  });
  console.log('BEFORE SCROLL:', JSON.stringify(infoBefore, null, 2));

  // Scroll down 250px so search bar sticks
  await page.evaluate(() => window.scrollBy(0, 300));
  await new Promise(r => setTimeout(r, 600));

  const infoAfter = await page.evaluate(() => {
    const header = document.querySelector('.app-header');
    const controls = document.querySelector('.sticky-menu-controls');
    const headerRect = header ? header.getBoundingClientRect() : null;
    const controlsRect = controls ? controls.getBoundingClientRect() : null;
    const cards = Array.from(document.querySelectorAll('.product-card')).map(c => {
      const r = c.getBoundingClientRect();
      const title = c.querySelector('.product-card-title, h3')?.innerText;
      return { title, top: r.top, bottom: r.bottom };
    });
    return {
      headerRect,
      controlsRect,
      gap: controlsRect && headerRect ? controlsRect.top - headerRect.bottom : null,
      cards: cards.slice(0, 4)
    };
  });
  console.log('AFTER SCROLL:', JSON.stringify(infoAfter, null, 2));

  await page.screenshot({ path: 'C:/Users/warely/.gemini/antigravity/brain/07e04198-333b-4ce6-be3c-9a5ebe3670a4/scratch_sticky_inspect.png' });

  await browser.close();
})();
