// 15x ramp: 150 req/s baseline -> 2,250 req/s peak, hold, then back down. Thresholds mirror the SLO.
// Usage: k6 run -e BASE_URL=http://localhost:8080 loadtest/k6-15x.js
import http from 'k6/http';
import { check } from 'k6';

export const options = {
  scenarios: {
    ramp: {
      executor: 'ramping-arrival-rate',
      startRate: 150, timeUnit: '1s',
      preAllocatedVUs: 500, maxVUs: 5000,
      stages: [
        { target: 150, duration: '2m' },   // baseline
        { target: 2250, duration: '2m' },  // 15x ramp (must be absorbed in < 5 min)
        { target: 2250, duration: '5m' },  // hold at peak
        { target: 150, duration: '3m' },   // scale back down
      ],
    },
  },
  thresholds: {
    http_req_failed: ['rate<0.001'],
    http_req_duration: ['p(95)<400'],
  },
};

export default function () {
  const r = http.get(`${__ENV.BASE_URL}/healthz`);
  check(r, { 'status 200': (x) => x.status === 200 });
}
