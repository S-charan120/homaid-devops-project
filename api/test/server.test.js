const test = require('node:test');
const assert = require('node:assert/strict');
const { app, start, setDatabaseForTests } = require('../src/server');

async function withServer(t, run) {
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve, reject) => {
    server.once('listening', resolve);
    server.once('error', reject);
  });
  t.after(() => new Promise(resolve => server.close(resolve)));
  await run(`http://127.0.0.1:${server.address().port}`);
}

test('health endpoint responds without MongoDB credentials', async t => {
  await withServer(t, async base => {
    const response = await fetch(`${base}/health`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { status: 'ok', service: 'homaid-api' });
  });
});

test('readiness returns 503 until MongoDB is connected', async t => {
  await withServer(t, async base => {
    const response = await fetch(`${base}/ready`);
    assert.equal(response.status, 503);
    assert.deepEqual(await response.json(), { status: 'not-ready' });
  });
});

test('readiness follows MongoDB reachability after startup', async t => {
  t.after(() => setDatabaseForTests(undefined));
  await withServer(t, async base => {
    setDatabaseForTests({ command: async () => ({ ok: 1 }) });
    let response = await fetch(`${base}/ready`);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { status: 'ready' });

    setDatabaseForTests({ command: async () => { throw new Error('connection refused'); } });
    response = await fetch(`${base}/ready`);
    assert.equal(response.status, 503);

    setDatabaseForTests({ command: () => new Promise(() => {}) }); // hangs: must time out
    response = await fetch(`${base}/ready`);
    assert.equal(response.status, 503);
  });
});

test('API starts and answers /health while MongoDB is still unreachable', async t => {
  const saved = { uri: process.env.MONGODB_URI, token: process.env.ADMIN_API_TOKEN };
  process.env.MONGODB_URI = 'mongodb://127.0.0.1:9/homaid'; // nothing listens on port 9
  process.env.ADMIN_API_TOKEN = 'test-only-token';
  const running = start({ listenPort: 0, serverSelectionTimeoutMS: 200 });
  t.after(async () => {
    await running.stop();
    process.env.MONGODB_URI = saved.uri;
    process.env.ADMIN_API_TOKEN = saved.token;
    if (saved.uri === undefined) delete process.env.MONGODB_URI;
    if (saved.token === undefined) delete process.env.ADMIN_API_TOKEN;
  });
  await new Promise(resolve => running.server.listening ? resolve() : running.server.once('listening', resolve));
  const base = `http://127.0.0.1:${running.server.address().port}`;

  const health = await fetch(`${base}/health`);
  assert.equal(health.status, 200);
  const ready = await fetch(`${base}/ready`);
  assert.equal(ready.status, 503);
  const booking = await fetch(`${base}/api/bookings`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' });
  assert.equal(booking.status, 503);
});

test('malformed JSON is rejected with a client error', async t => {
  await withServer(t, async base => {
    const response = await fetch(`${base}/api/bookings`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{invalid' });
    assert.equal(response.status, 400);
    assert.deepEqual(await response.json(), { error: 'invalid JSON' });
  });
});

test('metrics endpoint exposes request counters with route labels', async t => {
  await withServer(t, async base => {
    await fetch(`${base}/api/services/cleaning`);
    await fetch(`${base}/api/services/does-not-exist`);
    const response = await fetch(`${base}/metrics`);
    assert.equal(response.status, 200);
    const body = await response.text();
    assert.match(body, /homaid_http_requests_total\{[^}]*route="\/api\/services\/:id"[^}]*status_code="200"/);
    assert.match(body, /homaid_http_request_duration_seconds_bucket/);
    assert.doesNotMatch(body, /route="\/api\/services\/cleaning"/, 'raw URLs must not become labels');
  });
});
