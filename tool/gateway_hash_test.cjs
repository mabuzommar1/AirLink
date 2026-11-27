// Run with node tool/gateway_hash_test.cjs. Uses the exact shipped worker code.
const fs = require('node:fs'), vm = require('node:vm'), crypto = require('node:crypto'), assert = require('node:assert/strict');
const html = fs.readFileSync('assets/gateway.html', 'utf8');
const source = html.slice(html.indexOf('function hashWorker(){'), html.indexOf("const $=id=>"));
(async () => {
  for (const length of [0, 1, 3, 55, 56, 63, 64, 65, 1000, 2097153, 8388723]) {
    const bytes = crypto.randomBytes(length);
    let result;
    const context = {Uint8Array, Uint32Array, DataView, Math, Array, self: {postMessage: x => { if (x.hash) result = x.hash; if (x.error) throw Error(x.error); }}};
    vm.createContext(context);vm.runInContext(source + '\nhashWorker();', context);
    await context.self.onmessage({data: new Blob([bytes])});
    assert.equal(result, crypto.createHash('sha256').update(bytes).digest('hex'), `length ${length}`);
  }
  console.log('PASS: 11 browser incremental SHA-256 worker vectors, including multi-chunk files.');
})().catch(e => { console.error(e); process.exitCode = 1; });
