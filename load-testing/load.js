import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '30s', target: 3 },
    { duration: '45s', target: 10 },
    { duration: '90s', target: 12 },
    { duration: '15s', target: 0 }
  ],
  rps: 60,
  maxRedirects: 0,
  thresholds: {
    http_req_duration: ['p(95)<1500'],
    http_req_failed: [{ threshold: 'rate<0.05', abortOnFail: true, delayAbortEval: '20s' }],
    checks: ['rate>0.95']
  }
};

export default function () {
  const r = http.get('http://127.0.0.1:18080/api/quote?code=JAVA&quantity=10', { timeout: '3s' });
  check(r, { 'devis valide': res => res.status === 200 && res.json('totalCentimes') === 108000 });
  sleep(0.18);
}
