const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const root = path.dirname(__dirname);
const page = fs.readFileSync(path.join(root, "Eurozone-Converter.html"), "utf8");
const core = page.split('<script id="core">')[1].split("</script>")[0];
const api = vm.runInNewContext(core + "\n({snapshot,legacy,measures,decimal,parseAmount,exchange,currencyRates,formatted,convertUnit})");
const { snapshot, legacy, measures, decimal, parseAmount, exchange, currencyRates, formatted, convertUnit } = api;
const rates = currencyRates(snapshot);
const display = (amount, digits = 2, locale = "en-US") => formatted(amount, locale, digits);
const money = (input, a, b, digits) => display(exchange(decimal(input), rates, a, b), digits);

test("ECB units per euro and fixed conversion factors", () => {
  const xml = fs.readFileSync(path.join(__dirname, "fixtures", "ecb-daily-2026-12-24.xml"), "utf8");
  const actual = Object.fromEntries([...xml.matchAll(/currency='([A-Z]{3})' rate='([0-9.]+)'/g)].map(([,code,rate]) => [code,rate]));
  assert.equal(snapshot.date, xml.match(/<Cube time='([0-9-]+)'/)[1]);
  assert.deepEqual({...snapshot.rates}, actual);
  assert.equal(Object.keys(snapshot.rates).length, 29);
  assert.equal(Object.keys(legacy).length, 21);
  assert.equal(money("100", "USD", "EUR"), "93.50");
  assert.equal(money("1234.56", "USD", "EUR"), "1,154.33");
  assert.equal(money("1", "EUR", "USD", 4), "1.0695");
  assert.equal(money("100", "EUR", "JPY", 0), "17,321");
  assert.equal(money("0.83718", "GBP", "USD", 4), "1.0695");
  assert.equal(money("195.583", "DEM", "EUR"), "100.00");
  assert.equal(money("1.95583", "BGN", "EUR"), "1.00");
  assert.equal(money("753.45", "HRK", "EUR"), "100.00");
  assert.equal(money("193627", "ITL", "EUR"), "100.00");
  for (const [code, [, factor]] of Object.entries(legacy)) {
    assert.equal(money(factor, code, "EUR", 8), "1.00000000");
  }
});

test("Round once, halfway away from zero without binary floating point loss", () => {
  for (const [text, expected] of [["0.0049999","0.00"], ["-0.0049999","0.00"], ["-0.005","−0.01"],
      ["1.005","1.01"], ["2.675","2.68"], ["9007199254740993.555","9,007,199,254,740,993.56"]]) {
    assert.equal(display(decimal(text)), expected);
  }
  assert.equal(display(decimal("1234567.89"), 2, "de-DE"), "1.234.567,89");
  assert.equal(display(decimal("1234567.89"), 2, "fr-FR"), "1\u202f234\u202f567,89");
  for (const a of Object.keys(rates)) {
    for (const b of Object.keys(rates)) {
      const original = decimal("999999999999999999.0050001");
      const [n,d] = exchange(exchange(original,rates,a,b),rates,b,a);
      assert.equal(n * original[1], original[0] * d, a + " → " + b);
    }
  }
});

test("Localized amounts preserve signs, currency and digit groups", () => {
  for (const [text, code, expected] of [
    ["1.234,56 €","EUR","1,234.56"], ["1\u202f234,56 EUR","EUR","1,234.56"],
    ["−1\u00a0234.56","EUR","−1,234.56"], ["(US$1,234.56)","USD","−1,234.56"],
    ["$-1.23","USD","−1.23"], ["12’345.67","CHF","12,345.67"], [",05","EUR","0.05"],
    ["1,23,456.78","INR","123,456.78"], ["١٢٣٤٫٥٦","EUR","1,234.56"], ["1,234,567","USD","1,234,567.00"]
  ]) assert.equal(display(parseAmount(text, code).value), expected, text);
  assert.equal(parseAmount("").value, undefined);
  for (const text of ["1,234", "1.234", "$1,234", "USD 1.234"]) {
    assert.deepEqual(Array.from(parseAmount(text, "USD").choices), ["1234", "1.234"]);
  }
  for (const text of ["£10", "10 euros", "EUR 1.2", "--1", "1,2.3", "(+1)", "1 00", "1.2.34", "0e8",
    "NaN", "Infinity", ".", "(-1)", "9".repeat(25), "0.1234567890123", "<b>34</b>"]) {
    assert.throws(() => parseAmount(text, "USD"), undefined, text);
  }
});

test("Every regional profile is available and its formatted number parses", () => {
  const catalog = fs.readFileSync(path.join(root, "eurozone-profiles.tsv"), "utf8").trim().split(/\r?\n/).slice(1);
  const object = page.match(/const locales = (\{[^;]+\});/);
  const locales = JSON.parse(object[1]);
  assert.equal(Object.keys(locales).length, catalog.length);
  for (const row of catalog) {
    const [, name, culture] = row.split("|");
    assert.equal(locales[culture], name);
    const text = formatted(decimal("1234567.89"), culture, 2);
    assert.equal(display(parseAmount(text).value), "1,234,567.89", culture);
  }
});

test("Physical conversions, fuel reciprocity and boundaries", () => {
  const unit = (value,group,a,b) => formatted(convertUnit(decimal(value),group,a,b),"en-US",6,true);
  assert.equal(unit("32","Temperature","°F","°C"),"0");
  assert.equal(unit("212","Temperature","°F","°C"),"100");
  assert.equal(unit("-40","Temperature","°C","°F"),"−40");
  assert.equal(unit("0","Temperature","K","°F"),"−459.67");
  assert.equal(unit("60","Speed","mph","km/h"),"96.56064");
  assert.equal(unit("1","Distance","mi","km"),"1.609344");
  assert.equal(unit("1","Mass","lb","kg"),"0.453592");
  assert.equal(unit("1","Area","ac","m²"),"4,046.856422");
  assert.equal(unit("1","Volume","US gal","L"),"3.785412");
  assert.equal(unit("1","Volume","UK gal","L"),"4.54609");
  assert.equal(unit("30","Fuel economy","US mpg","L/100 km"),"7.840486");
  assert.equal(unit("30","Fuel economy","UK mpg","L/100 km"),"9.416031");
  assert.equal(unit("5","Fuel economy","L/100 km","km/L"),"20");
  assert.throws(() => unit("-273.16","Temperature","°C","K"), /absolute zero/);
  assert.throws(() => unit("0","Fuel economy","US mpg","L/100 km"), /greater than zero/);
  for (const [group, units] of Object.entries(measures)) {
    for (const a of Object.keys(units)) {
      for (const b of Object.keys(units)) {
        const [n,d] = convertUnit(convertUnit(decimal("25"),group,a,b),group,b,a);
        assert.equal(n,25n * d, a + " → " + b);
      }
    }
  }
});
