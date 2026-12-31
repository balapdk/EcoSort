'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const E = require('../site/logic.js');

const input = {
  batch: 'rb-101',
  material: 'Paper',
  weight: '25.50'
};

const now = '2030-05-20T10:00:00.000Z';

// V1 registration with V2 recovery fields.
test('registers normalized batch without mutating source', () => {
  const old = [];
  const next = E.register(old, input, '1', now);

  assert.equal(old.length, 0);

  assert.deepEqual(next[0], {
    id: '1',
    batch: 'RB-101',
    material: 'Paper',
    weight: 25.5,
    contaminationPercentage: 0,
    recoverableWeight: 25.5,
    residualWeight: 0,
    createdAt: now,
    status: 'pending'
  });
});

test('rejects duplicate batch IDs', () => {
  const r = E.register([], input, '1', now);

  assert.throws(() =>
    E.register(r, { ...input, batch: 'RB-101' }, '2', now)
  );

  assert.throws(() =>
    E.register(E.process(r, '1', now), input, '2', now)
  );
});

test('allows independent batches and sums weights', () => {
  const r = E.register(
    E.register([], input, '1', now),
    { ...input, batch: 'RB-102', weight: '10.25' },
    '2',
    now
  );

  assert.deepEqual(E.totals(r), {
    total: 2,
    pending: 2,
    processed: 0,
    weight: 35.75
  });
});

test('validates ID, material and weight boundaries', () => {
  const invalid = [
    { batch: '101' },
    { material: 'Food' },
    ...['', '0', '-1', '1000.01', '2.345', 'NaN', '1e2']
      .map(weight => ({ weight }))
  ];

  for (const bad of invalid) {
    assert.throws(() =>
      E.register([], { ...input, ...bad }, '1', now)
    );
  }

  for (const weight of ['0.01', '1000']) {
    assert.equal(
      E.register([], { ...input, weight }, '1', now)[0].weight,
      Number(weight)
    );
  }
});

test('processes pending batches and retains intake details', () => {
  const r = E.register([], input, '1', now);
  const next = E.process(r, '1', now);

  assert.equal(r[0].status, 'pending');
  assert.equal(next[0].status, 'processed');
  assert.equal(next[0].weight, 25.5);
  assert.equal(next[0].processedAt, now);
});

test('rejects invalid processing and registration operations', () => {
  const r = E.register([], input, '1', now);

  assert.throws(() => E.process(r, 'missing', now));
  assert.throws(() => E.process(E.process(r, '1', now), '1', now));

  assert.throws(() =>
    E.register(r, { ...input, batch: 'RB-102' }, '1', now)
  );

  assert.throws(() =>
    E.register([], input, '1', 'invalid')
  );
});

test('filters batches without changing totals', () => {
  const r = E.register(
    E.process(E.register([], input, '1', now), '1', now),
    { ...input, batch: 'RB-102', weight: '10.25' },
    '2',
    now
  );

  assert.equal(E.filter(r, 'processed').length, 1);
  assert.equal(E.filter(r, 'pending').length, 1);
  assert.equal(E.filter(r, 'all').length, 2);

  assert.deepEqual(E.totals(r), {
    total: 2,
    pending: 1,
    processed: 1,
    weight: 35.75
  });
});

// EcoSort V2 tests.

test('calculates recoverable and residual weight', () => {
  assert.deepEqual(E.calculateRecovery(100, 15), {
    contaminationPercentage: 15,
    recoverableWeight: 85,
    residualWeight: 15
  });
});

test('handles zero and full contamination', () => {
  assert.equal(
    E.calculateRecovery(100, 0).recoverableWeight,
    100
  );

  assert.equal(
    E.calculateRecovery(100, 100).residualWeight,
    100
  );
});

test('rejects invalid contamination percentages', () => {
  for (const contamination of [-1, 101, NaN, Infinity]) {
    assert.throws(() =>
      E.calculateRecovery(100, contamination)
    );
  }
});

test('registers V2 batch with contamination details', () => {
  const result = E.register([], {
    batch: 'RB-201',
    material: 'Paper',
    weight: '100',
    contamination: '15'
  }, 'v2-1', now);

  assert.equal(result[0].contaminationPercentage, 15);
  assert.equal(result[0].recoverableWeight, 85);
  assert.equal(result[0].residualWeight, 15);
});