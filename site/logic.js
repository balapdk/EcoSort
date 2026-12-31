(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) {
    module.exports = api;
  } else {
    root.EcoSort = api;
  }
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const materials = ['Paper', 'Plastic', 'Metal', 'Glass'];

  function calculateRecovery(weight, contamination) {
    if (!Number.isFinite(weight) || weight <= 0 || weight > 1000) {
      throw Error('Invalid weight.');
    }

    if (!Number.isFinite(contamination) ||
        contamination < 0 || contamination > 100) {
      throw Error('Contamination must be between 0 and 100%.');
    }

    const total = Math.round(weight * 100);
    const residual = Math.round(total * contamination / 100);

    return {
      contaminationPercentage: contamination,
      recoverableWeight: (total - residual) / 100,
      residualWeight: residual / 100
    };
  }

  function register(records, input, id, now = new Date().toISOString()) {
    const batch = String(input.batch || '').trim().toUpperCase();
    const weightText = String(input.weight ?? '').trim();
    const weight = Number(weightText);

    const contaminationText = String(input.contamination ?? '0').trim();
    const contamination = Number(contaminationText);

    if (!/^RB-\d{3,6}$/.test(batch)) {
      throw Error('Enter RB- followed by 3 to 6 digits.');
    }

    if (!materials.includes(input.material)) {
      throw Error('Select a valid material.');
    }

    if (!/^\d+(?:\.\d{1,2})?$/.test(weightText) ||
        weight <= 0 || weight > 1000) {
      throw Error('Invalid weight. Use up to two decimal places.');
    }

    if (!/^\d+(?:\.\d{1,2})?$/.test(contaminationText) ||
        contamination < 0 || contamination > 100) {
      throw Error('Invalid contamination percentage.');
    }

    if (!id || records.some(r => r.id === id)) {
      throw Error('Missing or duplicate record ID.');
    }

    if (records.some(r => r.batch === batch)) {
      throw Error('This batch ID is already registered.');
    }

    if (Number.isNaN(Date.parse(now))) {
      throw Error('Invalid intake timestamp.');
    }

    const recovery = calculateRecovery(weight, contamination);

    return [...records, {
      id,
      batch,
      material: input.material,
      weight,
      ...recovery,
      createdAt: now,
      status: 'pending'
    }];
  }

  function process(records, id, now = new Date().toISOString()) {
    if (!records.some(r => r.id === id && r.status === 'pending')) {
      throw Error('Pending batch not found.');
    }

    if (Number.isNaN(Date.parse(now))) {
      throw Error('Invalid processing timestamp.');
    }

    return records.map(r =>
      r.id === id
        ? { ...r, status: 'processed', processedAt: now }
        : r
    );
  }

  const filter = (records, status) =>
    records.filter(r => status === 'all' || r.status === status);

  const totals = records => ({
    total: records.length,
    pending: records.filter(r => r.status === 'pending').length,
    processed: records.filter(r => r.status === 'processed').length,
    weight: Math.round(
      records.reduce(
        (sum, r) => sum + Math.round(r.weight * 100),
        0
      )
    ) / 100
  });

  return {
    materials,
    register,
    process,
    filter,
    totals,
    calculateRecovery
  };
});