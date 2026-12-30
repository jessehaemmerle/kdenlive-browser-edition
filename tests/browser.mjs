// Öffnet die Weboberfläche wie ein Nutzer im Browser, wartet auf das
// gestreamte Bild und speichert einen Screenshot. Schlägt fehl, wenn nur
// eine leere Fläche oder kein ruhiges Bild ankommt.
//
//   node tests/browser.mjs <url> <benutzer> <passwort> <screenshot.png>
//
// Braucht Playwright (global installiert: NODE_PATH="$(npm root -g)").
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const [url, username, password, screenshotPath] = process.argv.slice(2);
if (!screenshotPath) {
    console.error('usage: node tests/browser.mjs <url> <user> <password> <screenshot.png>');
    process.exit(2);
}

const WAIT_SECONDS = 90;
const MIN_COLOURS = 40; // eine leere Fläche hat eine Farbe, Kdenlives Oberfläche Hunderte

const browser = await chromium.launch();
try {
    const context = await browser.newContext({
        httpCredentials: { username, password },
        ignoreHTTPSErrors: true, // selbstsigniertes Zertifikat auf Port 3001
        viewport: { width: 1600, height: 900 },
        deviceScaleFactor: 1,
    });
    const page = await context.newPage();
    const probe = await context.newPage();
    await page.goto(url);
    await page.bringToFront();

    // Tastet den Screenshot auf einem Raster ab: Anzahl unterschiedlicher
    // Farben und ein Fingerabdruck, um zwei Aufnahmen zu vergleichen.
    const sample = async (png) =>
        probe.evaluate(async (b64) => {
            const image = new Image();
            image.src = `data:image/png;base64,${b64}`;
            await image.decode();
            const canvas = new OffscreenCanvas(image.width, image.height);
            const g = canvas.getContext('2d');
            g.drawImage(image, 0, 0);
            const { data } = g.getImageData(0, 0, image.width, image.height);
            const colours = new Set();
            let fingerprint = 0;
            for (let y = 0; y < image.height; y += 8) {
                for (let x = 0; x < image.width; x += 8) {
                    const i = (y * image.width + x) * 4;
                    const colour = (data[i] << 16) | (data[i + 1] << 8) | data[i + 2];
                    colours.add(colour);
                    fingerprint = (Math.imul(fingerprint, 31) + colour) | 0;
                }
            }
            return { colours: colours.size, fingerprint };
        }, png.toString('base64'));

    // Direkt nach dem Verbinden stellt der Stream die Auflösung um und zeigt
    // kurz Bildfragmente. Erst ein Bild, das zweimal hintereinander gleich
    // aussieht, gilt als angekommen.
    let colours = 0;
    let stable = false;
    let previous = null;
    const deadline = Date.now() + WAIT_SECONDS * 1000;
    while (Date.now() < deadline && !stable) {
        await page.waitForTimeout(3000);
        const current = await sample(await page.screenshot());
        colours = current.colours;
        stable = colours >= MIN_COLOURS && previous === current.fingerprint;
        previous = current.fingerprint;
    }
    await page.screenshot({ path: screenshotPath });

    if (!stable) {
        console.error(`FAIL  nach ${WAIT_SECONDS} s kein ruhiges Bild (zuletzt ${colours} Farben)`);
        process.exitCode = 1;
    } else {
        console.log(`ok    gestreamtes Bild sichtbar (${colours} Farben), Screenshot: ${screenshotPath}`);
    }
} finally {
    await browser.close();
}
