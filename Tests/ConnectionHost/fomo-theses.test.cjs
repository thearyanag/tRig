const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const read = (name) => fs.readFileSync(path.join(__dirname,
  '../../Sources/TradingWorkspace/Services/Connections', name + '.swift'), 'utf8');
const prelude = read('FomoWebReadBridge').match(/static let prelude = #"""([\s\S]*?)"""#/)[1];
const source = read('FomoThesisBridge').match(/static let read = FomoWebReadBridge.prelude \+ #"""([\s\S]*?)"""#/)[1];
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const run = new AsyncFunction('location', 'performance', 'loadModule', 'window', 'expectedWallet',
  'mint', 'readID', 'readSlot', (prelude + source).replace(/await import\(/g, 'await loadModule('));
const root = 'https://fomo.family';
const wallet = 'So11111111111111111111111111111111111111112';
const mint = '6GmAFSYs4gk3FDao5FzzySQpPZaWsa4rUJHacpMpUNgx';
const id = '11111111-1111-4111-8111-111111111111';

async function fixture({legacy = false, changed = false, rows = [], status = 200} = {}) {
  let checks = 0;
  const identity = {status: 'authenticated', wallets: {solana: {address: wallet}},
    ...(legacy ? {privyDid: 'did:privy:example'} : {fomoUserId: id})};
  const portfolio = new AbortController();
  const window = {__trigPortfolioRead: {id: 'portfolio', controller: portfolio}};
  let requested = false;
  const modules = {
    [legacy ? 'client' : 'sha3']: {state: {getState: () => ({session: changed && checks++ ?
      {...identity, wallets: {solana: {address: 'new-wallet'}}} : identity})}},
    queryClient: {cache: {getQueryData: () => ({id, address: wallet})}},
    [legacy ? 'fomoFetch' : 'frameFetch']: {f: async (target, options) => {
      requested = true;
      assert.equal(target, '/feed/token/thesis?tokenAddress=' + mint + '&networkId=1399811149');
      assert.equal(options.method, 'GET');
      assert.equal(options.headers['X-Supported-Chains'], '1399811149');
      if (status !== 200) {
        if (legacy) throw {status};
        return {ok: false, status};
      }
      const envelope = {success: true, statusCode: 200, responseObject: {items: rows}};
      return legacy ? envelope : {ok: true, json: async () => envelope};
    }}
  };
  const names = Object.keys(modules).map(name => ({name: root + '/assets/' + name + '-v2-fixture.js'}));
  const result = await run({origin: root}, {getEntriesByType: () => names},
    async url => modules[new URL(url).pathname.split('/').at(-1).split('-v2-')[0]],
    window, wallet, mint, 'theses-1', '__trigThesesRead');
  assert.equal(requested, true);
  assert.equal(portfolio.signal.aborted, false);
  return result;
}

const first = {userHandle: 'reader', comment: {
  id: 'thesis-1', comment: 'Sample thesis', createdAt: '2026-12-01T10:45:00Z',
  privateField: 'should never leave WebKit'
}, authorTrade: {tokenAddress: mint, networkId: 1399811149}};

test('both Fomo session formats return only selected-asset thesis excerpts', async () => {
  for (const legacy of [false, true]) {
    const rows = [first, first, {
      comment: {id: 'other', comment: 'Wrong asset'},
      authorTrade: {tokenAddress: 'different', networkId: 1399811149}
    }];
    const result = await fixture({legacy, rows});
    assert.deepEqual(JSON.parse(result), [{
      id: 'thesis-1', author: 'reader', text: 'Sample thesis', timestamp: '2026-12-01T10:45:00.000Z'
    }]);
  }
});

test('Fomo distinguishes empty data, malformed rows, account changes, and provider failures', async () => {
  assert.deepEqual(JSON.parse(await fixture()), []);
  assert.deepEqual(await fixture({rows: [{comment: {id: 'invalid'}}]}), {state: 'invalidResponse'});
  assert.deepEqual(await fixture({rows: [first], changed: true}), {state: 'accountChanged'});
  for (const legacy of [false, true]) {
    assert.deepEqual(await fixture({legacy, status: 429}), {state: 'apiError', status: 429});
  }
});
