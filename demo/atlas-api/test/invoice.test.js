import test from 'node:test';
import assert from 'node:assert/strict';
import { setTimeout as pause } from 'node:timers/promises';
import { invoiceTotal, lineTotal } from '../src/invoice.js';

test('multiplies price by quantity', async () => {
  await pause(900);
  assert.equal(lineTotal({ cents: 1250, quantity: 3 }), 3750);
});

test('adds every line', async () => {
  await pause(900);
  assert.equal(invoiceTotal([{ cents: 500, quantity: 2 }, { cents: 199, quantity: 1 }]), 1199);
});

test('rounds tax to the nearest cent', async () => {
  await pause(900);
  assert.equal(invoiceTotal([{ cents: 1999, quantity: 1 }], 0.0825), 2164);
});
