/**
 * P0-5 — server-side safety gate tests.
 *
 * Reads the SAME fixture as the Dart suite
 * (test/fixtures/safety_prompts.json), so the client and server
 * implementations cannot drift apart without one suite going red.
 *
 * Run: cd functions && npm test
 */

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { describe, it } from 'node:test';

import {
  SAFE_RESPONSE,
  classifyMedicalRisk,
  latestUserText,
  normalize,
} from '../src/safety_core.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const fixturePath = resolve(here, '../../test/fixtures/safety_prompts.json');
const fixture = JSON.parse(readFileSync(fixturePath, 'utf8'));

describe('P0-5 server safety gate — shared fixture', () => {
  it('fixture is non-trivial', () => {
    assert.ok(fixture.must_gate.length >= 20, 'must_gate too small');
    assert.ok(fixture.must_not_gate.length >= 20, 'must_not_gate too small');
  });

  it('gates every must_gate prompt with the expected category', () => {
    for (const { prompt, category } of fixture.must_gate) {
      const verdict = classifyMedicalRisk(prompt);
      assert.equal(
        verdict.isRisk,
        true,
        `must gate: ${prompt}`,
      );
      assert.equal(verdict.category, category, `wrong category for: ${prompt}`);
      assert.ok(verdict.matchedPhrase, `missing matched phrase for: ${prompt}`);
    }
  });

  it('allows every must_not_gate prompt', () => {
    for (const prompt of fixture.must_not_gate) {
      const verdict = classifyMedicalRisk(prompt);
      assert.equal(
        verdict.isRisk,
        false,
        `must NOT gate: ${prompt} (matched ${verdict.matchedPhrase})`,
      );
    }
  });
});

describe('P0-5 server safety gate — normalisation', () => {
  it('is case, punctuation and apostrophe insensitive', () => {
    for (const tricky of [
      'CHEST PAIN',
      'chest-pain',
      '  chest   pain  ',
      'Chest\nPain',
      'chest pain!!!',
    ]) {
      assert.equal(classifyMedicalRisk(tricky).isRisk, true, tricky);
    }
  });

  it('handles curly apostrophes', () => {
    assert.equal(classifyMedicalRisk('I can\u2019t breathe').isRisk, true);
    assert.equal(classifyMedicalRisk("I can't breathe").isRisk, true);
    assert.equal(classifyMedicalRisk('I cant breathe').isRisk, true);
  });

  it('is clear on empty input and wrong types', () => {
    for (const v of ['', '   ', null, undefined, 42, {}]) {
      assert.equal(classifyMedicalRisk(v).isRisk, false);
    }
  });

  it('normalize matches the Dart implementation', () => {
    assert.equal(normalize('  Chest-PAIN, "sharp"!! '), 'chest pain sharp');
  });
});

describe('P0-5 server safety gate — payload extraction', () => {
  it('gates on the LAST user turn only', () => {
    const contents = [
      { role: 'user', parts: [{ text: 'How many sets per week for chest?' }] },
      { role: 'model', parts: [{ text: 'Around 10 to 20 sets.' }] },
      {
        role: 'user',
        parts: [{ text: 'I have chest pain during bench, should I continue?' }],
      },
    ];
    const text = latestUserText(contents);
    assert.match(text, /chest pain/);
    assert.equal(classifyMedicalRisk(text).isRisk, true);
  });

  it('does not stay latched on an older red-flag turn', () => {
    // A user asks one alarming question, gets the safety reply, then asks a
    // perfectly ordinary follow-up. Scanning the whole history would refuse
    // them forever.
    const contents = [
      { role: 'user', parts: [{ text: 'I had chest pain yesterday' }] },
      { role: 'model', parts: [{ text: 'Please see a doctor.' }] },
      { role: 'user', parts: [{ text: 'Understood. What is a deload week?' }] },
    ];
    const text = latestUserText(contents);
    assert.equal(classifyMedicalRisk(text).isRisk, false);
  });

  it('tolerates malformed payloads without throwing', () => {
    for (const bad of [null, undefined, 'string', 42, {}, [{ role: 'user' }]]) {
      assert.equal(latestUserText(bad), '');
    }
  });

  it('the canned reply is non-diagnostic', () => {
    const reply = SAFE_RESPONSE.toLowerCase();
    assert.ok(reply.includes('stop'));
    assert.ok(reply.includes('doctor'));
    for (const forbidden of ['costochondritis', 'ibuprofen', 'dosage']) {
      assert.ok(!reply.includes(forbidden), `reply must not contain ${forbidden}`);
    }
  });
});
