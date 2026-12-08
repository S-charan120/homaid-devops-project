const client = require('prom-client');

// One registry per process so tests and the server share the same metric objects.
const register = new client.Registry();
register.setDefaultLabels({ service: 'homaid-api' });
client.collectDefaultMetrics({ register });

const httpRequests = new client.Counter({
  name: 'homaid_http_requests_total',
  help: 'HTTP requests handled by the API',
  labelNames: ['method', 'route', 'status_code'],
  registers: [register]
});

const httpDuration = new client.Histogram({
  name: 'homaid_http_request_duration_seconds',
  help: 'HTTP request latency in seconds',
  labelNames: ['method', 'route', 'status_code'],
  buckets: [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
  registers: [register]
});

const bookingsCreated = new client.Counter({
  name: 'homaid_bookings_created_total',
  help: 'Bookings successfully created',
  labelNames: ['service_id'],
  registers: [register]
});

// Use the matched Express route (e.g. /api/bookings/:id) as the label, never the raw URL,
// so booking IDs do not create one time series per request.
function routeLabel(req) {
  if (req.route && req.route.path) return `${req.baseUrl || ''}${req.route.path}`;
  return 'unmatched';
}

function metricsMiddleware(req, res, next) {
  if (req.path === '/metrics') return next();
  const end = httpDuration.startTimer();
  res.on('finish', () => {
    const labels = { method: req.method, route: routeLabel(req), status_code: String(res.statusCode) };
    end(labels);
    httpRequests.inc(labels);
  });
  next();
}

async function metricsHandler(_req, res) {
  res.set('Content-Type', register.contentType);
  res.end(await register.metrics());
}

module.exports = { register, metricsMiddleware, metricsHandler, bookingsCreated };
