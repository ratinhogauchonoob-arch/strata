// Checks that every ui/js/lang/xx.js file lines up with the English texts in ui/js/i18n.js.
// Run: node tests/i18n_check.mjs   (exit code 1 if anything is off)
Object.defineProperty(globalThis, "navigator", { value: { language: "en" }, configurable: true });
const { _test } = await import("../ui/js/i18n.js");
const en = { T: _test.T.map((r) => r[0]), P: _test.PREFIX.map((r) => r[0]), R: _test.RX.map((r) => r[0].source) };
const TOKENS = ["KytyPS5", "PS5PCEM", "eboot.bin", "nvngx_dlss.dll", "→", "F9", "F2", "GPL", "1280×720", "strata.gbxstudios.com", ".bak", ".zar", "E:\\PS5Games", "144 Hz", "8 GB", "16 GB", "50"];
let failed = false;
for (const l of ["de", "fr", "it", "ru"]) {
  const d = (await import(`../ui/js/lang/${l}.js`)).default;
  const bad = [];
  for (const k of ["T", "P", "R"]) if (d[k].length !== en[k].length) bad.push(`${k} has ${d[k].length}, English has ${en[k].length}`);
  en.R.forEach((src, i) => {
    if (/\(Three\|Four\)/.test(src)) return; // the count is optional in the translation
    const n = (src.match(/\((?!\?)/g) || []).length - (src.match(/\\\(/g) || []).length;
    for (let k = 1; k <= n; k++) if (!String(d.R[i]).includes("$" + k)) bad.push(`R${i} missing $${k}`);
  });
  en.P.forEach((p, i) => { if (p.endsWith(" ") !== String(d.P[i]).endsWith(" ")) bad.push(`P${i} trailing space`); });
  en.T.forEach((s, i) => { for (const t of TOKENS) if (s.includes(t) && !String(d.T[i]).includes(t)) bad.push(`T${i} lost "${t}"`); });
  console.log(l, bad.length ? bad : "ok");
  if (bad.length) failed = true;
}
process.exit(failed ? 1 : 0);
