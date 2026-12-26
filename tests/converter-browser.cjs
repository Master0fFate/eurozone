const assert = require("node:assert/strict");
const { chromium, webkit } = require("playwright-core");
const { pathToFileURL } = require("node:url");
const path = require("node:path");
const fs = require("node:fs");

const file = path.resolve(__dirname, "..", "Eurozone-Converter.html");
const url = process.env.EUROZONE_TEST_URL || pathToFileURL(file).href;

async function check(browser) {
  const context = await browser.newContext({ locale: "en-US", reducedMotion: "reduce" });
  const page = await context.newPage();
  const errors = [];
  page.on("pageerror", error => errors.push(error.message));
  page.on("request", request => { if (request.url() !== url) errors.push(request.url()); });
  page.setDefaultTimeout(5000);
  await page.goto(url);
  const input = page.getByRole("textbox", { name: "Amount", exact: true });
  const result = () => page.locator("output").innerText();
  const text = id => page.locator("#" + id).innerText();
  const click = name => page.getByRole("button", { name, exact: true }).click();
  const select = (name, value) => page.getByRole("combobox", { name }).selectOption(value);

  assert.equal(await result(), "93.50");
  assert.match(await text("stamp"), /ECB · 24 Dec 2026/);
  const advance = browser.browserType().name() === "webkit" && process.platform === "darwin" ? "Alt+Tab" : "Tab";
  await page.keyboard.press(advance);
  assert.equal(await page.locator(":focus").getAttribute("id"), "format");
  for (const id of ["currency","units","amount","from","swap","to","copy"]) {
    await page.keyboard.press(advance);
    assert.equal(await page.locator(":focus").getAttribute("id"), id);
  }
  await input.fill("$1,234.56");
  assert.equal(await result(), "1,154.33");
  await select("Result number format", "de-DE");
  assert.equal(await result(), "1.154,33");
  await click("Swap currencies");
  assert.equal(await text("fromCode"), "EUR");
  assert.equal(await input.inputValue(), "1,234.56");
  assert.equal(await result(), "1.320,36");
  await click("Swap currencies");
  await input.fill("1,234");
  assert.equal(await result(), "—");
  assert.equal(await page.locator("#copy").isVisible(), false);
  await page.getByRole("button", {name: /Decimal/}).click();
  assert.equal(await result(), "1,15");
  await page.getByRole("button", {name: /Whole/}).click();
  assert.equal(await result(), "1.153,81");
  assert.equal(await input.inputValue(), "1,234");
  await input.fill("");
  assert.equal(await result(), "—");
  await input.fill("£100");
  assert.equal(await input.getAttribute("aria-invalid"), "true");
  await input.fill("100");
  assert.equal(await input.getAttribute("aria-invalid"), "false");
  await select("From currency", "DEM");
  assert.equal(await result(), "51,13");
  assert.match(await text("stamp"), /Fixed/);
  await page.locator("summary").click();
  assert.match(await text("method"), /1,95583 DEM/);
  await select("From currency", "USD");
  assert.match(await text("method"), /1,0695 USD/);
  await select("To currency", "JPY");
  assert.match(await result(), /^\d{2}\.\d{3}$/);
  await select("To currency", "EUR");

  const rates = fs.readFileSync(file, "utf8").split("const legacy")[0].split("const snapshot =")[1];
  const codes = [...rates.matchAll(/([A-Z]{3}): "([\d.]+)"/g)];
  const entries = codes.map(([, code, value]) => '<Cube currency="' + code + '" rate="' + (code === "USD" ? "2" : value) + '"/>').join("");
  assert.equal(codes.length, 29);
  const xml = '<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01" xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref">' +
    '<Cube><Cube time="2026-12-24">' + entries + '</Cube></Cube></gesmes:Envelope>';
  const upload = async value => {
    await page.locator("#import").setInputFiles({ name: "daily.xml", mimeType: "application/xml", buffer: Buffer.from(value) });
    await page.waitForFunction(() => !document.getElementById("import").disabled);
  };
  await upload(xml);
  assert.match(await text("stamp"), /Imported/);
  assert.equal(await result(), "50,00");
  for (const bad of ["", "<broken>", "<!DOCTYPE a>" + xml, xml.replace("2026-12-24", "2026-02-31"),
      xml.replace("2026-12-24", "2026-12-23"), xml.replace("2026-12-24", "9999-12-24"),
      xml.replace('rate="2"', 'rate="0"'), xml.replace("USD", "EUR"), xml.replace("USD", "GBP"),
      xml.replace("USD", "ZZZ"), xml.replace("USD", "usd"), xml.replace('rate="2"', 'rate="NaN"'),
      xml.replace('rate="2"', 'rate="-1"'), xml.replace("</Cube>", '</Cube><Cube time="2026-12-23"/>'),
      "a".repeat(65537)]) {
    await upload(bad);
    assert.match(await text("fileNote"), /Choose|too large/);
    assert.equal(await result(), "50,00");
  }
  if (await page.evaluate(() => {
    try { return !!localStorage.getItem("eurozone.daily.v1"); } catch { return false; }
  })) {
    await input.fill("45");
    await page.reload();
    assert.equal(await input.inputValue(), "100");
    assert.equal(await result(), "50,00");
    if (!await page.locator("#reset").isVisible()) await page.locator("summary").click();
  }
  await click("Restore bundled rates");
  assert.equal(await result(), "93,50");

  await page.evaluate(() => Object.defineProperty(navigator, "clipboard", {value: undefined, configurable: true}));
  await click("Copy");
  await page.getByRole("textbox", { name: "Copy result manually" }).waitFor();
  assert.equal(await page.locator("#manualCopy").inputValue(), "93,50");
  await click("Units");
  assert.equal(await result(), "20");
  await input.fill("-500");
  assert.match(await text("issue"), /absolute zero/);
  await select("Measurement", "Fuel economy");
  await input.fill("30");
  assert.equal(await result(), "7,840486");
  await select("From unit", "UK mpg");
  assert.equal(await result(), "9,416031");
  await click("Currency");
  assert.equal(await input.inputValue(), "100");
  await input.fill("123456789012345678901234.56789");
  assert.match(await text("parsed"), /123\.456\.789\.012/);
  await select("To currency", "IDR");
  await select("Result number format", "eu-ES");

  for (const width of [320,375,410,768,1280]) {
    await page.setViewportSize({width, height: 800});
    for (const size of [100,150,200]) {
      await page.evaluate(size => { document.documentElement.style.fontSize = size + "%"; }, size);
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - innerWidth);
      assert.ok(overflow <= 1, "Horizontal overflow of " + overflow + " at " + width + "px / " + size + "%");
    }
  }
  assert.deepEqual(errors, []);
  console.log("Conversion, keyboard, clipboard fallback, rate file handling and reflow passed in " + browser.version());
  await context.close();
}

async function main() {
  const engine = process.env.EUROZONE_BROWSER;
  const executablePath = process.env.EUROZONE_CHROME;
  const browser = engine === "webkit" ? await webkit.launch() :
    await chromium.launch(executablePath ? { executablePath } : { channel: engine || "chrome" });
  try { await check(browser); }
  finally { await browser.close(); }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
