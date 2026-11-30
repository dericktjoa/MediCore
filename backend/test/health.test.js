const test = require('node:test');
const assert = require('node:assert/strict');
const { app } = require('../server');

test('health endpoint reports the application is available', async () => {
  const server = app.listen(0);

  try {
    const address = server.address();
    const response = await fetch(`http://127.0.0.1:${address.port}/healthz`);

    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { status: 'ok' });

    const readinessResponse = await fetch(`http://127.0.0.1:${address.port}/readyz`);
    assert.equal(readinessResponse.status, 503);
    assert.deepEqual(await readinessResponse.json(), { status: 'not_ready' });

    const metricsResponse = await fetch(`http://127.0.0.1:${address.port}/metrics`);
    const metrics = await metricsResponse.text();
    assert.equal(metricsResponse.status, 200);
    assert.match(metrics, /http_requests_total\{method="GET",route="\/healthz",status_code="200"\} 1/);
  } finally {
    await new Promise((resolve, reject) => {
      server.close((error) => (error ? reject(error) : resolve()));
    });
  }
});
