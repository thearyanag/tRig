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
  'mint', 'readID', 'readSlot', 'lastID', (prelude + source).replace(/await import\(/g, 'await loadModule('));
const root = 'https://fomo.family';
const wallet = 'So11111111111111111111111111111111111111112';
const mint = '6GmAFSYs4gk3FDao5FzzySQpPZaWsa4rUJHacpMpUNgx';
const id = '11111111-1111-4111-8111-111111111111';

async function fixture({legacy = false, changed = false, rows = [], status = 200, after = '', hasNextPage = false} = {}) {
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
      const params = new URLSearchParams({tokenAddress: mint, networkId: '1399811149'});
      if (after) params.set('lastId', after);
      assert.equal(target, '/feed/token/thesis?' + params);
      assert.equal(options.method, 'GET');
      assert.equal(options.headers['X-Supported-Chains'], '1399811149');
      if (status !== 200) {
        if (legacy) throw {status};
        return {ok: false, status};
      }
      const envelope = {success: true, statusCode: 200, responseObject: {items: rows, hasNextPage}};
      return legacy ? envelope : {ok: true, json: async () => envelope};
    }}
  };
  const names = Object.keys(modules).map(name => ({name: root + '/assets/' + name + '-v2-fixture.js'}));
  const result = await run({origin: root}, {getEntriesByType: () => names},
    async url => modules[new URL(url).pathname.split('/').at(-1).split('-v2-')[0]],
    window, wallet, mint, 'theses-1', '__trigThesesRead', after);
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
    assert.deepEqual(JSON.parse(result), {posts: [{
      id: 'thesis-1', author: 'reader', text: 'Sample thesis', timestamp: '2026-12-01T10:45:00.000Z'
    }], nextID: null});
  }
});

test('Fomo distinguishes empty data, malformed rows, account changes, and provider failures', async () => {
  assert.deepEqual(JSON.parse(await fixture()), {posts: [], nextID: null});
  assert.deepEqual(await fixture({rows: [{comment: {id: 'invalid'}}]}), {state: 'invalidResponse'});
  assert.deepEqual(await fixture({rows: [first], changed: true}), {state: 'accountChanged'});
  for (const legacy of [false, true]) {
    assert.deepEqual(await fixture({legacy, status: 429}), {state: 'apiError', status: 429});
  }
});

test('Fomo uses the last feed item ID as the next cursor, even when the last row has no displayable thesis', async () => {
  const rows = [first, {id: 'feed-item-24', comment: {id: 'filtered', comment: ''}}];
  const page = JSON.parse(await fixture({rows, hasNextPage: true}));
  assert.equal(page.posts.length, 1);
  assert.equal(page.nextID, 'feed-item-24');
  const repeated = JSON.parse(await fixture({rows, hasNextPage: true, after: page.nextID}));
  assert.equal(repeated.nextID, null);
});

test('Fomo keeps only the attached position’s numeric stats and distinguishes missing values from zero', async () => {
  const open = {...first, authorTrade: {...first.authorTrade,
    usdValue: '1240', humanTokenAmount: 2000, unrealizedPnlUsd: 194.47, percentageUnrealizedPnl: '18.6',
    realizedPnlUsd: 0, percentageRealizedPnl: '', privateField: 'never include this'}};
  const closed = {...first, comment: {...first.comment, id: 'closed'}, authorTrade: {...first.authorTrade,
    closedAt: '2026-12-01T10:45:00Z', realizedPnlUsd: '-24.50', percentageRealizedPnl: -12.1}};
  const {posts} = JSON.parse(await fixture({rows: [open, closed]}));
  assert.deepEqual(posts[0].position, {closed: false, value: 1240, holding: 2000,
    unrealized: 194.47, realized: 0, unrealizedPercent: 18.6, realizedPercent: null});
  assert.deepEqual(posts[1].position, {closed: true, value: null, holding: null,
    unrealized: null, realized: -24.5, unrealizedPercent: null, realizedPercent: -12.1});
});
