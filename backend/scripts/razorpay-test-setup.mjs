#!/usr/bin/env node
/* global process, console, fetch, Buffer */
/**
 * Razorpay TEST-mode setup for local development (API.md 75).
 *
 *   node scripts/razorpay-test-setup.mjs
 *
 * Asks for your Razorpay test key id (rzp_test_...) and secret, creates the
 * ₹99 monthly "Talk It Out Premium" plan in your Razorpay test account (or
 * reuses one that exists), and writes RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET,
 * RAZORPAY_PLAN_ID and RAZORPAY_WEBHOOK_SECRET into backend/.env (gitignored).
 * Live keys (rzp_live_...) are refused: this is for testing only.
 */
import { randomBytes } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { createInterface } from 'node:readline/promises';
import { fileURLToPath } from 'node:url';

const ENV = join(dirname(fileURLToPath(import.meta.url)), '..', '.env');
const PLAN_NAME = 'Talk It Out Premium';
const AMOUNT_PAISE = 9900;

async function ask(rl, q, current) {
  const a = (await rl.question(current ? `${q} [keep current]: ` : `${q}: `)).trim();
  return a || current || '';
}

function readEnv() {
  return existsSync(ENV) ? readFileSync(ENV, 'utf8') : '';
}

function getVar(text, key) {
  const m = text.match(new RegExp(`^${key}=(.*)$`, 'm'));
  return m ? m[1].trim() : '';
}

function setVar(text, key, value) {
  const line = `${key}=${value}`;
  return new RegExp(`^${key}=.*$`, 'm').test(text)
    ? text.replace(new RegExp(`^${key}=.*$`, 'm'), line)
    : `${text.replace(/\n?$/, '\n')}${line}\n`;
}

async function razorpay(path, keyId, secret, init = {}) {
  const res = await fetch(`https://api.razorpay.com/v1${path}`, {
    ...init,
    headers: {
      Authorization: `Basic ${Buffer.from(`${keyId}:${secret}`).toString('base64')}`,
      'Content-Type': 'application/json',
      ...(init.headers ?? {}),
    },
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const why = body?.error?.description ?? res.statusText;
    throw new Error(`Razorpay ${path}: ${res.status} ${why}`);
  }
  return body;
}

const rl = createInterface({ input: process.stdin, output: process.stdout });
let env = readEnv();
const keyId = process.env.RZP_KEY_ID || (await ask(rl, 'Razorpay test key id (rzp_test_...)', getVar(env, 'RAZORPAY_KEY_ID')));
const secret = process.env.RZP_KEY_SECRET || (await ask(rl, 'Razorpay test key secret', getVar(env, 'RAZORPAY_KEY_SECRET')));
rl.close();

if (!keyId.startsWith('rzp_test_')) {
  console.error('Use a TEST key id (it starts with rzp_test_). Live keys are not set up by this script.');
  process.exit(1);
}
if (!secret) {
  console.error('The key secret is required.');
  process.exit(1);
}

const plans = await razorpay('/plans?count=100', keyId, secret);
let plan = (plans.items ?? []).find(
  (p) => p.item?.name === PLAN_NAME && p.item?.amount === AMOUNT_PAISE && p.period === 'monthly',
);
if (plan) {
  console.log(`Reusing plan ${plan.id} (${PLAN_NAME}, ₹99 monthly).`);
} else {
  plan = await razorpay('/plans', keyId, secret, {
    method: 'POST',
    body: JSON.stringify({
      period: 'monthly',
      interval: 1,
      item: { name: PLAN_NAME, amount: AMOUNT_PAISE, currency: 'INR', description: 'Monthly Premium (test mode)' },
    }),
  });
  console.log(`Created plan ${plan.id} (${PLAN_NAME}, ₹99 monthly).`);
}

env = setVar(env, 'RAZORPAY_KEY_ID', keyId);
env = setVar(env, 'RAZORPAY_KEY_SECRET', secret);
env = setVar(env, 'RAZORPAY_PLAN_ID', plan.id);
if (!getVar(env, 'RAZORPAY_WEBHOOK_SECRET')) {
  env = setVar(env, 'RAZORPAY_WEBHOOK_SECRET', randomBytes(24).toString('hex'));
}
writeFileSync(ENV, env);
console.log('Wrote the RAZORPAY_* values to backend/.env (not committed). Restart the backend to use them.');
