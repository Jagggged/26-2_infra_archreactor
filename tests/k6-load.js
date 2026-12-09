import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'https://127.0.0.1';

export const options = {
  insecureSkipTLSVerify: true,
  stages: [
    { duration: '10s', target: 25 },
    { duration: '30s', target: 25 },
    { duration: '5s', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.02'],
    http_req_duration: ['p(95)<3000'],
  },
};

const SAMPLE_C = JSON.stringify({
  content: 'int main() { int s = 0; for (int i = 1; i <= 5; i++) { s += i; } return s; }',
  lang: 'c',
  compiler_opt: '-O0',
  compile_profile: 'rv32im',
});

const HEADERS = { 'Content-Type': 'application/json', 'Accept-Encoding': 'gzip' };

export default function () {
  const resFe = http.get(`${BASE_URL}/`);
  check(resFe, { 'FE 200': (r) => r.status === 200 });

  const resHealth = http.get(`${BASE_URL}/api/v1/health`);
  check(resHealth, { 'Health 200': (r) => r.status === 200 });

  const resCompile = http.post(`${BASE_URL}/api/v1/build/compile`, SAMPLE_C, { headers: HEADERS });
  const okCompile = check(resCompile, {
    'Compile 201': (r) => r.status === 201,
    'Has token': (r) => Boolean(r.json('simulation_token')),
  });

  if (okCompile) {
    const token = resCompile.json('simulation_token');
    const simPayload = JSON.stringify({
      simulation_token: token,
      mode: 'pipeline',
      max_cycles: 200,
    });
    const resSim = http.post(`${BASE_URL}/api/v1/simulation/run`, simPayload, { headers: HEADERS });
    check(resSim, { 'Sim 200': (r) => r.status === 200 });
  }

  sleep(0.2);
}
